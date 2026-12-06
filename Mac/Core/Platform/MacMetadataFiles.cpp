// MacMetadataFiles.cpp -- see MacMetadataFiles.h.
//
// The two settings reach every way of compressing and extracting:
//  - extracting (SZExtractor) puts the names into the censor as recursive excludes, exactly
//    -xr!._* -xr!.DS_Store -xr!__MACOSX;
//  - compressing (SZUpdater: Add to Archive, the Finder menu, 7zG a, File > Add at an archive
//    root) filters the list UpdateArchive's EnumerateItems made, through the guarded hook
//    g_Apple_Update_FilterDirItems in CPP/7zip/UI/Common/Update.cpp, inside a
//    CMacMetadataCompressScope that has the censor's include entries. Censor patterns cannot
//    say "inside a pick but not the pick": where an item lands in the censor depends on the
//    path mode and on how its path splits into the pair prefix. A move's cleanup of the
//    folders it empties (MacMetadata_RemoveLoneDSStore) is done by SZUpdater's callback;
//  - the panel's archive-folder operations go through the Agent, which takes no censor. Two
//    guarded hooks in CPP/7zip/UI/Agent ask this file instead (Mac/docs/upstream-patches.md):
//    g_Apple_Agent_ExtractCensor gives CAgentFolder::Extract the same excludes as a censor node
//    (CArchiveExtractCallback skips what it excludes), and g_Apple_Agent_FilterDirItems takes
//    the matching files and folders out of the list CAgent::DoOperation is about to add.
// Both answer only inside a CMacMetadataExcludeScope of the calling thread, which the bridge
// opens when the app asks for it, so a temp-open or Quick Look of a `._x` item is untouched.

#include "../../../CPP/Common/Common.h"

#include <dirent.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include <string>
#include <set>
#include <utility>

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

CMacMetadataExcludeScope::CMacMetadataExcludeScope(bool exclude):
    _previous(t_ExcludeMacMetadata)
{
  t_ExcludeMacMetadata = exclude;
}

CMacMetadataExcludeScope::~CMacMetadataExcludeScope()
{
  t_ExcludeMacMetadata = _previous;
}

static bool HasMacName(const UStringVector &parts, unsigned begin, unsigned end)
{
  for (unsigned k = begin; k < end; k++)
    if (MacMetadata_IsName(parts[k]))
      return true;
  return false;
}

static bool HasMacName(const UStringVector &parts)
{
  return HasMacName(parts, 0, parts.Size());
}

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

// ---- extracting out of an archive folder (g_Apple_Agent_ExtractCensor) ----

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

// ---- adding to an archive folder (CopyFrom, g_Apple_Agent_FilterDirItems) ----

// The items below the archive folder the files go into (logPrefix, "Sub/" or empty) that have a
// Mac component below the picked item -- `Foo/._a.txt`, `Foo/.DS_Store`,
// `Foo/__MACOSX/Foo/._a.txt` -- are dropped. As on the extract side (MacMetadataFiles.swift) and
// in UpdateArchive below, nothing is left out of a picked item that is a Mac file or folder
// itself or lies inside one (`__MACOSX/Foo` picked), nor when the archive folder the files go
// into is inside `__MACOSX`. The sources of a move are only deleted when the update processed
// them, so a file left out stays where it was.
static void Apple_Agent_FilterDirItems(CDirItems &dirItems, const UString &logPrefix)
{
  if (!t_ExcludeMacMetadata)
    return;
  {
    UStringVector prefixParts;
    SplitPathToParts(logPrefix, prefixParts);
    if (HasMacName(prefixParts))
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

// ---- compressing (UpdateArchive: g_Apple_Update_FilterDirItems) ----

// What one include entry names. Paths are compared as text with the item paths the walk made,
// which keep the spelling of the entry (`./Foo/x`, `Foo/__MACOSX/../x`).
struct CRoot
{
  enum EKind { kPick, kRecursiveName, kWildcardBase };
  EKind Kind;
  UString Base;      // kPick: the pick; otherwise the literal folder the entry starts in ("" = cwd)
  UString Name;      // kRecursiveName: the name matched at any depth below Base
  UStringVector Context;  // Base made absolute and normalised as text: the folders it lies in
};

struct CMacMetadataCompressState
{
  CObjectVector<CRoot> Roots;
  // The `.DS_Store` files the filter left out, by identity (st_dev, st_ino from the scan), so
  // that no other spelling of the same file -- another case on a case-insensitive volume, a
  // symlinked ancestor, `A/./.DS_Store` -- escapes (MacMetadata_RemoveLoneDSStore).
  std::set<std::pair<UInt64, UInt64> > LeftOutDSStores;
};

static thread_local CMacMetadataCompressState *t_Compress = NULL;

static UString StripTrailingSeparators(const UString &path)
{
  UString s = path;
  while (s.Len() > 1 && s.Back() == WCHAR_PATH_SEPARATOR)
    s.DeleteBack();
  return s;
}

// `path` made absolute against the current directory, with `.` and `..` resolved as text (the
// file system is not asked: no symlink is followed, nothing is mounted).
static UStringVector NormalizedParts(const UString &path, const UString &cwd)
{
  UStringVector raw, parts;
  if (path.IsEmpty() || path[0] != WCHAR_PATH_SEPARATOR)
    SplitPathToParts(cwd, raw);
  UStringVector own;
  SplitPathToParts(path, own);
  raw += own;
  FOR_VECTOR (i, raw)
  {
    const UString &part = raw[i];
    if (part.IsEmpty() || part == L".")
      continue;
    if (part == L"..")
    {
      if (!parts.IsEmpty())
        parts.DeleteBack();
      continue;
    }
    parts.Add(part);
  }
  return parts;
}

static UString JoinParts(const UStringVector &parts, unsigned count, bool absolute)
{
  UString s;
  if (absolute)
    s.Add_PathSepar();
  for (unsigned i = 0; i < count; i++)
  {
    if (i != 0)
      s.Add_PathSepar();
    s += parts[i];
  }
  return s;
}

CMacMetadataCompressScope::CMacMetadataCompressScope(
    const CObjectVector<CMacMetadataIncludeSpec> &specs, bool active):
    _previous(t_Compress), _state(NULL)
{
  if (!active)
    return;
  _state = new CMacMetadataCompressState;
  UString cwd;
  {
    char buf[4096];
    if (getcwd(buf, sizeof(buf)))
      cwd = fs2us(FString(buf));
  }
  FOR_VECTOR (i, specs)
  {
    const CMacMetadataIncludeSpec &spec = specs[i];
    const UString path = StripTrailingSeparators(spec.Path);
    if (path.IsEmpty())
      continue;
    const bool absolute = path[0] == WCHAR_PATH_SEPARATOR;
    UStringVector parts;
    SplitPathToParts(path, parts);
    if (absolute && !parts.IsEmpty() && parts[0].IsEmpty())
      parts.Delete(0);
    unsigned wild = parts.Size();
    if (spec.WildcardMatching)
      FOR_VECTOR (k, parts)
        if (DoesNameContainWildcard(parts[k]))
        {
          wild = k;
          break;
        }
    CRoot root;
    if (wild < parts.Size())
    {
      root.Kind = CRoot::kWildcardBase;
      root.Base = JoinParts(parts, wild, absolute);
    }
    else if (spec.Recursive && !parts.IsEmpty())
    {
      root.Kind = CRoot::kRecursiveName;
      root.Base = JoinParts(parts, parts.Size() - 1, absolute);
      root.Name = parts.Back();
    }
    else
    {
      root.Kind = CRoot::kPick;
      root.Base = path;
    }
    root.Context = NormalizedParts(root.Base, cwd);
    _state->Roots.Add(root);
  }
  t_Compress = _state;
}

CMacMetadataCompressScope::~CMacMetadataCompressScope()
{
  if (_state)
    t_Compress = _previous;
  delete _state;
}

// Whether `path` is `root` or lies below it; "" (the current directory) holds every relative path.
static bool IsUnder(const UString &path, const UString &root)
{
  if (root.IsEmpty())
    return path.IsEmpty() || path[0] != WCHAR_PATH_SEPARATOR;
  if (!path.IsPrefixedBy(root))
    return false;
  if (path.Len() == root.Len())
    return true;
  return root.Back() == WCHAR_PATH_SEPARATOR || path[root.Len()] == WCHAR_PATH_SEPARATOR;
}

// The components of `path` below `root` (IsUnder(path, root) holds).
static UStringVector PartsBelow(const UString &path, const UString &root)
{
  UStringVector parts;
  if (path.Len() == root.Len())
    return parts;
  unsigned start = root.Len();
  if (start != 0 && root.Back() != WCHAR_PATH_SEPARATOR)
    start++;
  SplitPathToParts(path.Ptr(start), parts);
  return parts;
}

// For each item, by its physical path, the deepest root that holds it:
//  - the item is a pick (named without a wildcard, or matched by name with -r): kept;
//  - the root is, or lies in, a Mac item (`__MACOSX/Foo` or `._notes` picked, `__MACOSX/*.txt`,
//    a relative entry from a current directory inside `__MACOSX`): kept;
//  - otherwise the item is left out when a component below the root is a Mac name.
// An item no root holds (none should be) is judged by its whole archive path.
static void Apple_Update_FilterDirItems(CDirItems &dirItems)
{
  if (!t_Compress)
    return;
  const CObjectVector<CRoot> &roots = t_Compress->Roots;
  for (unsigned i = dirItems.Items.Size(); i != 0;)
  {
    i--;
    const UString phy = fs2us(dirItems.GetPhyPath(i));
    bool found = false;
    unsigned bestLen = 0;
    bool bestIsPick = false, bestInMac = false;
    UStringVector bestBelow;
    FOR_VECTOR (r, roots)
    {
      const CRoot &root = roots[r];
      if (!IsUnder(phy, root.Base))
        continue;
      UStringVector below = PartsBelow(phy, root.Base);
      unsigned len = root.Base.Len();
      bool isPick = root.Kind == CRoot::kPick && below.IsEmpty();
      bool inMac = HasMacName(root.Context);
      if (root.Kind == CRoot::kRecursiveName)
      {
        // The deepest component with the name that is not inside Mac content: the pick that
        // holds this item. A `Foo` inside `Foo/__MACOSX` is part of what is left out, and so is
        // a `._notes` inside `__MACOSX/sub` (`-r ._notes`): no root holds it then, and the
        // fallback below leaves it out by its archive path.
        int match = -1;
        FOR_VECTOR (k, below)
        {
          if (below[k] == root.Name)
            match = (int)k;
          if (MacMetadata_IsName(below[k]))
            break;
        }
        if (match < 0)
          continue;
        const unsigned m = (unsigned)match;
        inMac = inMac || HasMacName(below, 0, m + 1);
        for (unsigned k = 0; k <= m; k++)
          len += below[k].Len() + 1;
        isPick = m + 1 == below.Size();
        below.DeleteFrontal(m + 1);
      }
      const bool better = !found || len > bestLen
          || (len == bestLen && root.Kind != CRoot::kWildcardBase);
      if (!better)
        continue;
      found = true;
      bestLen = len;
      bestIsPick = isPick;
      bestInMac = inMac;
      bestBelow = below;
    }
    bool excluded;
    if (!found)
    {
      UStringVector parts;
      SplitPathToParts(dirItems.GetLogPath(i), parts);
      excluded = HasMacName(parts);
    }
    else
      excluded = !bestIsPick && !bestInMac && HasMacName(bestBelow);
    if (!excluded)
      continue;
    const CDirItem &item = dirItems.Items[i];
    if (!item.IsDir() && item.Name == L".DS_Store")
      t_Compress->LeftOutDSStores.insert(std::make_pair((UInt64)item.dev, (UInt64)item.ino));
    RemoveItem(dirItems, i);
  }
  // One file can be in the list more than once, under any spelling (the folder `A` and the pick
  // `A/.ds_store`, or `Link/.DS_Store` through a symlinked folder). Whatever is archived in any
  // copy is the engine's to keep or delete, so it never counts as "left out".
  if (t_Compress->LeftOutDSStores.empty())
    return;
  FOR_VECTOR (i, dirItems.Items)
  {
    const CDirItem &item = dirItems.Items[i];
    if (!item.IsDir())
      t_Compress->LeftOutDSStores.erase(std::make_pair((UInt64)item.dev, (UInt64)item.ino));
  }
}

// The only entry of `dir` (lstat: not followed) when it is a regular `.DS_Store`; "" otherwise.
static std::string LoneDSStore(const std::string &dir)
{
  DIR *d = opendir(dir.c_str());
  if (!d)
    return std::string();
  std::string found;
  bool other = false;
  while (struct dirent *e = readdir(d))
  {
    const std::string name = e->d_name;
    if (name == "." || name == "..")
      continue;
    if (name != ".DS_Store" || !found.empty())
    {
      other = true;
      break;
    }
    found = dir + "/" + name;
  }
  closedir(d);
  if (other || found.empty())
    return std::string();
  struct stat st;
  if (lstat(found.c_str(), &st) != 0 || !S_ISREG(st.st_mode))
    return std::string();
  return found;
}

static const unsigned kNoRemoveFlags = UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND;

// Whether rmdir(dir) can succeed once dir is empty: the parent writable and searchable, neither
// folder locked (uchg / schg / append-only), and in a sticky parent the folder or the parent
// ours (or we are root).
static bool CanRemoveDir(const std::string &dir, const struct stat &dirSt)
{
  const size_t slash = dir.rfind('/');
  const std::string parent = slash == std::string::npos ? "." : (slash == 0 ? "/" : dir.substr(0, slash));
  struct stat parentSt;     // followed: a symlinked parent (/tmp) is judged by its target
  if (stat(parent.c_str(), &parentSt) != 0)
    return false;
  if (access(parent.c_str(), W_OK | X_OK) != 0 || access(dir.c_str(), W_OK | X_OK) != 0)
    return false;
  if ((dirSt.st_flags & kNoRemoveFlags) != 0 || (parentSt.st_flags & kNoRemoveFlags) != 0)
    return false;
  if ((parentSt.st_mode & S_ISVTX) != 0)
  {
    const uid_t me = geteuid();
    if (me != 0 && dirSt.st_uid != me && parentSt.st_uid != me)
      return false;
  }
  return true;
}

bool MacMetadata_RemoveLoneDSStore(const FString &dirPath, FString &removedPath)
{
  if (!t_Compress)
    return false;
  std::string dir(dirPath.Ptr());
  while (dir.size() > 1 && dir.back() == '/')
    dir.pop_back();
  struct stat st;
  if (dir.empty() || lstat(dir.c_str(), &st) != 0 || !S_ISDIR(st.st_mode))
    return false;     // gone, or a symlink: its target is not this move's to clean
  const std::string lone = LoneDSStore(dir);
  struct stat fileSt;
  if (lone.empty() || lstat(lone.c_str(), &fileSt) != 0
      || t_Compress->LeftOutDSStores.count(std::make_pair((UInt64)fileSt.st_dev, (UInt64)fileSt.st_ino)) == 0)
    return false;     // not left out by this archive: archived (and kept by the engine), or new.
                      // A left-out one that Finder replaced atomically during the move has a new
                      // inode and is kept too, and so is its folder: the intended, safe outcome.
  if (!CanRemoveDir(dir, st))
    return false;     // the folder would stay anyway: leave its view settings alone
  // Looked at again right before the unlink: something may have arrived meanwhile, or the file
  // may have been replaced (same name, another inode).
  const std::string path = LoneDSStore(dir);
  struct stat again;
  if (path != lone || lstat(path.c_str(), &again) != 0 || !S_ISREG(again.st_mode)
      || again.st_dev != fileSt.st_dev || again.st_ino != fileSt.st_ino
      || unlink(path.c_str()) != 0)
    return false;
  removedPath = path.c_str();
  return true;
}

__attribute__((constructor))
static void InstallMacMetadataHooks()
{
  g_Apple_Agent_ExtractCensor = Apple_Agent_ExtractCensor;
  g_Apple_Agent_FilterDirItems = Apple_Agent_FilterDirItems;
  g_Apple_Update_FilterDirItems = Apple_Update_FilterDirItems;
}
