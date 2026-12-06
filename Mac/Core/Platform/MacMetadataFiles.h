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
//  - a move (delete after compressing) also removes, from a folder it empties, the `.DS_Store`
//    and the `._X` whose `X` it archived and deleted, so the folder goes away.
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
