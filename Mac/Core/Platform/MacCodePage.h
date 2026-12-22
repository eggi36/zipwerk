// MacCodePage.h -- the code page names in legacy archives are read with (MacCodePage.cpp).

#ifndef ZIP7_INC_MAC_CODE_PAGE_H
#define ZIP7_INC_MAC_CODE_PAGE_H

#include "../../../CPP/Common/MyString.h"

// The preference that overrides the automatic choice: 0 = automatic, 65001 = UTF-8 only
// (the behaviour of 7-Zip's POSIX build), any other value a Windows code page number.
extern const char * const kMacCodePagePrefKey;   // "Options.ArchiveNameCodePage"

// The OEM code page Windows uses for a language (BCP 47 tag, "de-DE", "zh-Hant-TW"); 437 when
// the language has none of its own. The script subtag wins: "zh-Hans-TW" is 936, "sr-Latn" 852.
UInt32 MacCodePage_ForLanguage(const char *lang);
// MacCodePage_ForLanguage of the user's first preferred language, computed once.
UInt32 MacCodePage_SystemOEM();
// The value of the preference, 0 when it is absent or names a code page macOS cannot decode.
// Cached until the next write through NMacPrefs or MacCodePage_Invalidate(); thread-safe.
UInt32 MacCodePage_Selected();
// Makes the next MacCodePage_Selected() read the preference again: called when an archive is
// opened, so a change made by another process (the app, while an extension reads) is seen.
void MacCodePage_Invalidate();
// Whether macOS can decode this Windows code page.
bool MacCodePage_IsSupported(UInt32 codePage);
// Decodes bytes with a Windows code page, U+FFFD for each byte it does not have; false when the
// code page is unknown.
bool MacCodePage_Decode(UString &dest, const char *bytes, unsigned len, UInt32 codePage);

#endif
