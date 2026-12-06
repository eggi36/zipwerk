// MacMetadataFiles.h -- the files macOS writes next to the user's own: Archive Utility's
// `__MACOSX` folder, AppleDouble `._*` companions and Finder's `.DS_Store` (Options > Settings,
// "Leave out Mac files when compressing / extracting"; MacMetadataFiles.cpp).

#ifndef ZIP7_INC_MAC_METADATA_FILES_H
#define ZIP7_INC_MAC_METADATA_FILES_H

#include "../../../CPP/Common/MyString.h"
#include "../../../CPP/Common/Wildcard.h"

// One path component: "__MACOSX", ".DS_Store" or "._<anything>" (case-sensitive, like the censor
// entries below on macOS).
bool MacMetadata_IsName(const UString &name);

// The recursive excludes -xr!__MACOSX -xr!._* -xr!.DS_Store, added to a censor before
// AddPathsToCensor (SZExtractor).
void MacMetadata_AddExcludes(NWildcard::CCensor &censor);

// While an instance lives, the archive-folder operations of this thread leave the Mac files out:
// CAgentFolder::Extract / CopyTo (copying or extracting out of an archive in a panel) and
// CAgent::DoOperation (CopyFrom: adding files to an open archive). Both are reached through
// guarded hooks in CPP/7zip/UI/Agent (Mac/docs/upstream-patches.md); the bridge
// (SZFolderOperations.mm) opens a scope around the one engine call it makes, which runs on the
// calling thread.
class CMacMetadataExcludeScope
{
  bool _previous;
public:
  explicit CMacMetadataExcludeScope(bool exclude);
  ~CMacMetadataExcludeScope();
  CMacMetadataExcludeScope(const CMacMetadataExcludeScope &) = delete;
  CMacMetadataExcludeScope &operator=(const CMacMetadataExcludeScope &) = delete;
};

// A move (delete after compressing) with the Mac files left out, inside a
// CMacMetadataCompressScope: before UpdateArchive removes an emptied source folder, the
// `.DS_Store` that is the folder's only entry (Finder's view settings, nothing of the user's) is
// removed so the folder can go -- only one the filter left out of this archive (one that was
// archived and then changed is kept, as the engine keeps it), and only when the folder can then
// be removed. Nothing happens to a symlink, or to a folder holding anything else: a `._X` keeps
// X's resource fork and extended attributes, which were not archived. True with the removed
// file's path in `removedPath`.
bool MacMetadata_RemoveLoneDSStore(const FString &dirPath, FString &removedPath);

// One include entry of the censor, as SZUpdater gives it (SZAddSpecToCensor).
struct CMacMetadataIncludeSpec
{
  UString Path;           // as given: absolute, or relative to the current directory
  bool Recursive;         // the name also matches at any depth below its folder (-r)
  bool WildcardMatching;  // `*` and `?` are wildcards
};

struct CMacMetadataCompressState;

// While an instance is active, UpdateArchive on this thread (SZUpdater) leaves out the Mac files
// inside what the include entries `specs` name (MacMetadataFiles.cpp, the guarded hooks in
// CPP/7zip/UI/Common/Update.cpp):
//  - an item named without a wildcard -- given as a path, or matched by name at any depth with
//    -r -- is a pick: always added, whole when it is a Mac item or lies inside one;
//  - below a pick, and below the literal folder of a wildcard entry (`__MACOSX/*.txt` is below
//    `__MACOSX`), the Mac components are left out, unless that pick or folder is or lies in a
//    Mac item;
class CMacMetadataCompressScope
{
  CMacMetadataCompressState *_previous;
  CMacMetadataCompressState *_state;
public:
  // active == false: no filtering (and nothing changed for the thread).
  CMacMetadataCompressScope(const CObjectVector<CMacMetadataIncludeSpec> &specs, bool active);
  ~CMacMetadataCompressScope();
  CMacMetadataCompressScope(const CMacMetadataCompressScope &) = delete;
  CMacMetadataCompressScope &operator=(const CMacMetadataCompressScope &) = delete;
};

#endif
