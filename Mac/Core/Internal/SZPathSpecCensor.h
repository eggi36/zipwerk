// SZPathSpecCensor.h -- an SZPathSpec as a censor entry (SZUpdater.mm), shared by the update and
// extract drivers. Objective-C++ only.

#ifndef SZ_PATH_SPEC_CENSOR_H
#define SZ_PATH_SPEC_CENSOR_H

#import "SZUpdater.h"
#include "../../../CPP/Common/Wildcard.h"

NS_ASSUME_NONNULL_BEGIN

// `AddNameToCensor` (ArchiveCommandLine.cpp:474-495).
void SZAddSpecToCensor(NWildcard::CCensor &censor, SZPathSpec *spec);

NS_ASSUME_NONNULL_END

#endif
