// MacMetadataFiles.cpp -- see MacMetadataFiles.h.
//
// The two settings reach every way of compressing and extracting:
//  - the 7zG-style paths (SZUpdater, SZExtractor) put the names into the censor as recursive
//    excludes, exactly -xr!._* -xr!.DS_Store -xr!__MACOSX;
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
}

__attribute__((constructor))
static void InstallMacMetadataHooks()
{
  g_Apple_Agent_ExtractCensor = Apple_Agent_ExtractCensor;
  g_Apple_Agent_FilterDirItems = Apple_Agent_FilterDirItems;
}
