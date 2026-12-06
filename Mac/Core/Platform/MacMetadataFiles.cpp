// MacMetadataFiles.cpp -- see MacMetadataFiles.h.
//
// The two settings reach every way of compressing and extracting:
//  - extracting (SZExtractor) puts the names into the censor as recursive excludes, exactly
//    -xr!._* -xr!.DS_Store -xr!__MACOSX;
//  - compressing (SZUpdater: Add to Archive, the Finder menu, 7zG a, File > Add at an archive
//    root) filters the list UpdateArchive's EnumerateItems made, through the guarded hook
//    g_Apple_Update_FilterDirItems in CPP/7zip/UI/Common/Update.cpp, inside a
//    CMacMetadataPicksScope that names the items the user picked. Censor patterns cannot say
//    "inside a pick but not the pick": where an item lands in the censor depends on the path
//    mode and on how its path splits into the pair prefix;
//  - the panel's archive-folder operations go through the Agent, which takes no censor. Two
//    guarded hooks in CPP/7zip/UI/Agent ask this file instead (Mac/docs/upstream-patches.md):
//    g_Apple_Agent_ExtractCensor gives CAgentFolder::Extract the same excludes as a censor node
//    (CArchiveExtractCallback skips what it excludes), and g_Apple_Agent_FilterDirItems takes
//    the matching files and folders out of the list CAgent::DoOperation is about to add.
// Both answer only inside a CMacMetadataExcludeScope of the calling thread, which the bridge
// opens when the app asks for it, so a temp-open or Quick Look of a `._x` item is untouched.

#include "../../../CPP/Common/Common.h"

#include "../../../CPP/7zip/UI/Common/DirItem.h"

#include "MacMetadataFiles.h"

extern const NWildcard::CCensorNode *(*g_Apple_Agent_ExtractCensor)();
extern void (*g_Apple_Agent_FilterDirItems)(CDirItems &dirItems, const UString &logPrefix);
extern void (*g_Apple_Update_FilterDirItems)(CDirItems &dirItems);

bool MacMetadata_IsName(const UString &name)
{
  return name == L"__MACOSX" || name == L".DS_Store" || name.IsPrefixedBy(L"._");
}

void MacMetadata_AddExcludes(NWildcard::CCensor &censor)
{
  NWildcard::CCensorPathProps props;
  props.Recursive = true;
  censor.AddPreItem(false, UString(L"__MACOSX"), props);
  censor.AddPreItem(false, UString(L"._*"), props);
  censor.AddPreItem(false, UString(L".DS_Store"), props);
}

static thread_local bool t_ExcludeMacMetadata = false;
static thread_local const UStringVector *t_Picks = NULL;

CMacMetadataExcludeScope::CMacMetadataExcludeScope(bool exclude):
    _previous(t_ExcludeMacMetadata)
{
  t_ExcludeMacMetadata = exclude;
}

CMacMetadataExcludeScope::~CMacMetadataExcludeScope()
{
  t_ExcludeMacMetadata = _previous;
}

// "everything but the Mac files": the include wildcard "*" and the three recursive excludes,
// as SZExtractor builds it. Built once, never changed, never destroyed (an extraction can still
// run while exit() destroys statics); CCensorNode::CheckPathVect only reads it.
CMacMetadataPicksScope::CMacMetadataPicksScope(const UStringVector &picks, bool active):
    _previous(t_Picks)
{
  if (!active)
    return;
  for (unsigned i = 0; i < picks.Size(); i++)
  {
    UString pick = picks[i];
    while (pick.Len() > 1 && pick.Back() == WCHAR_PATH_SEPARATOR)
      pick.DeleteBack();
    if (!pick.IsEmpty())
      _picks.Add(pick);
  }
  t_Picks = &_picks;
}

CMacMetadataPicksScope::~CMacMetadataPicksScope()
{
  t_Picks = _previous;
}

static const NWildcard::CCensorNode *ExcludeNode()
{
  static const NWildcard::CCensor *s_censor = []()
  {
    NWildcard::CCensor *censor = new NWildcard::CCensor;
    censor->AddPreItem_Wildcard();
    MacMetadata_AddExcludes(*censor);
    censor->AddPathsToCensor(NWildcard::k_RelatPath);
    censor->ExtendExclude();
    return censor;
  }();
  return &s_censor->Pairs.Front().Head;
}

static const NWildcard::CCensorNode *Apple_Agent_ExtractCensor()
{
  return t_ExcludeMacMetadata ? ExcludeNode() : NULL;
}

// The items below the archive folder the files go into (logPrefix, "Sub/" or empty) that have a
// Mac component below the picked item -- `Foo/._a.txt`, `Foo/.DS_Store`,
// `Foo/__MACOSX/Foo/._a.txt` -- are dropped. As on the extract side (MacMetadataFiles.swift) and
// with the censor excludes (CompressMacMetadata), nothing is left out of a picked item that is a
// Mac file or folder itself or lies inside one (`__MACOSX/Foo` picked), nor when the archive
// folder the files go into is inside `__MACOSX`.
// Nothing else refers to an item by its index at this point (prefixes are a separate list), and
// the sources of a move are only deleted when the update processed them, so a file left out
// stays where it was.
// Takes item i out of the list and its counts out of Stat. Nothing else refers to an item by its
// index at this point (prefixes are a separate list).
static void RemoveItem(CDirItems &dirItems, unsigned i)
{
  const CDirItem &item = dirItems.Items[i];
  if (item.IsDir())
  {
    if (dirItems.Stat.NumDirs != 0)
      dirItems.Stat.NumDirs--;
  }
  else
  {
    if (dirItems.Stat.NumFiles != 0)
      dirItems.Stat.NumFiles--;
    if (dirItems.Stat.FilesSize >= item.Size)
      dirItems.Stat.FilesSize -= item.Size;
  }
  dirItems.Items.Delete(i);
}

static bool HasMacName(const UStringVector &parts, unsigned begin, unsigned end)
{
  for (unsigned k = begin; k < end; k++)
    if (MacMetadata_IsName(parts[k]))
      return true;
  return false;
}

static void Apple_Agent_FilterDirItems(CDirItems &dirItems, const UString &logPrefix)
{
  if (!t_ExcludeMacMetadata)
    return;
  {
    UStringVector prefixParts;
    SplitPathToParts(logPrefix, prefixParts);
    if (HasMacName(prefixParts, 0, prefixParts.Size()))
      return;
  }
  for (unsigned i = dirItems.Items.Size(); i != 0;)
  {
    i--;
    UString path = dirItems.GetLogPath(i);
    if (!logPrefix.IsEmpty() && path.IsPrefixedBy(logPrefix))
      path.DeleteFrontal(logPrefix.Len());
    UStringVector parts;
    SplitPathToParts(path, parts);
    if (parts.Size() < 2 || !HasMacName(parts, 1, parts.Size()))
      continue;     // the picked item itself, or nothing of the Mac's inside it
    // The picked item and the folders it lies in on disk: the physical path without what is
    // below the pick.
    UStringVector phyParts;
    SplitPathToParts(fs2us(dirItems.GetPhyPath(i)), phyParts);
    const unsigned below = parts.Size() - 1;
    if (phyParts.Size() > below && HasMacName(phyParts, 0, phyParts.Size() - below))
      continue;     // inside a picked Mac item, or a pick inside `__MACOSX`
    RemoveItem(dirItems, i);
  }
}

// UpdateArchive's list (SZUpdater). Each item is matched by its physical path -- the path as
// the user gave it, whatever the path mode and the censor's pair layout -- against the picks:
//  - a pick itself is always added (a dropped `._notes`, `__MACOSX`);
//  - inside a pick, an item with a Mac component below the pick is left out, unless the pick is
//    a Mac item or lies inside one (`__MACOSX/Foo` picked), as on the extract side
//    (MacMetadataFiles.swift);
//  - an item under no pick (found by a wildcard, `7zG a arc.7z *.txt`) is left out when a
//    component of its archive path is a Mac name.
static bool IsUnder(const UString &path, const UString &root)
{
  if (!path.IsPrefixedBy(root))
    return false;
  if (path.Len() == root.Len())
    return true;
  return root.Back() == WCHAR_PATH_SEPARATOR || path[root.Len()] == WCHAR_PATH_SEPARATOR;
}

static void Apple_Update_FilterDirItems(CDirItems &dirItems)
{
  if (!t_Picks)
    return;
  const UStringVector &picks = *t_Picks;
  for (unsigned i = dirItems.Items.Size(); i != 0;)
  {
    i--;
    const UString phy = fs2us(dirItems.GetPhyPath(i));
    int best = -1;
    FOR_VECTOR (k, picks)
      if (IsUnder(phy, picks[k]) && (best < 0 || picks[k].Len() > picks[(unsigned)best].Len()))
        best = (int)k;
    bool excluded;
    if (best >= 0)
    {
      const UString &pick = picks[(unsigned)best];
      if (phy.Len() == pick.Len())
        continue;                     // the pick itself
      UStringVector pickParts;
      SplitPathToParts(pick, pickParts);
      if (HasMacName(pickParts, 0, pickParts.Size()))
        continue;                     // inside a picked Mac item, or a pick inside `__MACOSX`
      UStringVector below;
      SplitPathToParts(phy.Ptr(pick.Len() + (pick.Back() == WCHAR_PATH_SEPARATOR ? 0 : 1)), below);
      excluded = HasMacName(below, 0, below.Size());
    }
    else
    {
      UStringVector parts;
      SplitPathToParts(dirItems.GetLogPath(i), parts);
      excluded = HasMacName(parts, 0, parts.Size());
    }
    if (excluded)
      RemoveItem(dirItems, i);
  }
}

__attribute__((constructor))
static void InstallMacMetadataHooks()
{
  g_Apple_Agent_ExtractCensor = Apple_Agent_ExtractCensor;
  g_Apple_Agent_FilterDirItems = Apple_Agent_FilterDirItems;
  g_Apple_Update_FilterDirItems = Apple_Update_FilterDirItems;
}
