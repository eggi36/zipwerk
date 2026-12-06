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

#endif
