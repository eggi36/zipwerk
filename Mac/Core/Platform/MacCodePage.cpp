// MacCodePage.cpp -- how names in legacy archives are read. An archive entry whose name carries no
// UTF-8 mark (a zip without the language-encoding flag, arj, lzh, cpio, an ISO without Joliet ...)
// is asked for with CP_OEMCP. Windows 7-Zip then uses the system's OEM code page (850 on a German
// Windows, 936 on a Chinese one); the POSIX build of 7-Zip decodes every name as UTF-8 and drops
// the bytes that are not, so "B\x81cher.txt" from a DOS zip became "Bcher.txt".
//
// Here, like on Windows, a name that is not valid UTF-8 is decoded with an OEM code page: the one
// that goes with the user's first preferred language, or the one picked in Options > Settings
// ("Options.ArchiveNameCodePage"; 0 = automatic). Names that are plain ASCII or valid UTF-8 keep
// the UTF-8 path, so archives made on a Mac or on Linux without the flag still read correctly.
// A code page given explicitly (the zip "cp" property, -mcp=936) is honoured as given.
//
// Installed into CPP/Common/StringConvert.cpp through the guarded hook
// g_Apple_MultiByteToUnicode (Mac/docs/upstream-patches.md).

#include <CoreFoundation/CoreFoundation.h>

#include <string.h>

#include "../../../CPP/Common/MyString.h"
#include "../../../CPP/Common/MyWindows.h"
#include "../../../CPP/Common/UTFConvert.h"

#include "MacCodePage.h"
#include "MacPrefs.h"

extern bool (*g_Apple_MultiByteToUnicode)(UString &dest, const AString &src, UINT codePage);

const char * const kMacCodePagePrefKey = "Options.ArchiveNameCodePage";

UInt32 MacCodePage_ForLanguage(const char *lang)
{
  if (!lang || !*lang)
    return 437;
  // The primary subtag, lower case ("zh" from "zh-Hans-CN").
  char primary[8];
  unsigned n = 0;
  while (lang[n] && lang[n] != '-' && lang[n] != '_' && n + 1 < sizeof(primary))
  {
    char c = lang[n];
    if (c >= 'A' && c <= 'Z')
      c = (char)(c - 'A' + 'a');
    primary[n++] = c;
  }
  primary[n] = 0;

  if (strcmp(primary, "zh") == 0)
  {
    // Traditional script, or a region that writes it, is Big5 (950); everything else GBK (936).
    const char *rest = lang + n;
    if (strstr(rest, "Hant") || strstr(rest, "TW") || strstr(rest, "HK") || strstr(rest, "MO"))
      return 950;
    return 936;
  }

  static const struct { const char *lang; UInt32 cp; } kTable[] =
  {
    { "ja", 932 }, { "ko", 949 }, { "th", 874 }, { "vi", 1258 },
    { "el", 737 }, { "he", 862 }, { "iw", 862 },
    { "ar", 720 }, { "fa", 720 }, { "ur", 720 },
    { "tr", 857 }, { "az", 857 },
    { "et", 775 }, { "lt", 775 }, { "lv", 775 },
    { "ru", 866 }, { "uk", 866 }, { "be", 866 }, { "bg", 866 }, { "mk", 866 },
    { "sr", 866 }, { "kk", 866 }, { "ky", 866 }, { "tt", 866 },
    { "pl", 852 }, { "cs", 852 }, { "sk", 852 }, { "hu", 852 }, { "hr", 852 },
    { "sl", 852 }, { "ro", 852 }, { "sq", 852 }, { "bs", 852 },
    { "de", 850 }, { "fr", 850 }, { "es", 850 }, { "it", 850 }, { "nl", 850 },
    { "pt", 850 }, { "da", 850 }, { "nb", 850 }, { "nn", 850 }, { "no", 850 },
    { "sv", 850 }, { "fi", 850 }, { "is", 850 }, { "ca", 850 }, { "eu", 850 },
    { "gl", 850 }, { "ga", 850 }, { "af", 850 }, { "id", 850 }, { "ms", 850 },
    { "rm", 850 }, { "lb", 850 }, { "fo", 850 },
  };
  for (size_t i = 0; i < sizeof(kTable) / sizeof(kTable[0]); i++)
    if (strcmp(primary, kTable[i].lang) == 0)
      return kTable[i].cp;
  return 437;   // en and every language without an OEM code page of its own
}

static UInt32 ComputeSystemOEM()
{
  char buf[64] = "en";
  CFArrayRef langs = CFLocaleCopyPreferredLanguages();
  if (langs)
  {
    if (CFArrayGetCount(langs) > 0)
    {
      CFStringRef first = (CFStringRef)CFArrayGetValueAtIndex(langs, 0);
      if (first && CFGetTypeID(first) == CFStringGetTypeID())
        CFStringGetCString(first, buf, sizeof(buf), kCFStringEncodingASCII);
    }
    CFRelease(langs);
  }
  return MacCodePage_ForLanguage(buf);
}

UInt32 MacCodePage_SystemOEM()
{
  static const UInt32 s_cp = ComputeSystemOEM();   // thread-safe static initialisation
  return s_cp;
}

static CFStringEncoding EncodingFor(UInt32 codePage)
{
  if (codePage == 0 || codePage == CP_OEMCP || codePage == CP_UTF8)
    return kCFStringEncodingInvalidId;
  return CFStringConvertWindowsCodepageToEncoding(codePage);
}

bool MacCodePage_IsSupported(UInt32 codePage)
{
  const CFStringEncoding enc = EncodingFor(codePage);
  return enc != kCFStringEncodingInvalidId && CFStringIsEncodingAvailable(enc);
}

UInt32 MacCodePage_Selected()
{
  UInt32 v = 0;
  if (!NMacPrefs::GetUInt32(kMacCodePagePrefKey, v))
    return 0;
  return (v == CP_UTF8 || MacCodePage_IsSupported(v)) ? v : 0;
}

bool MacCodePage_Decode(UString &dest, const char *bytes, unsigned len, UInt32 codePage)
{
  const CFStringEncoding enc = EncodingFor(codePage);
  if (enc == kCFStringEncodingInvalidId)
    return false;
  CFStringRef s = CFStringCreateWithBytes(kCFAllocatorDefault, (const UInt8 *)bytes, (CFIndex)len, enc, false);
  if (!s)
    return false;
  const CFIndex count = CFStringGetLength(s);
  const CFRange range = CFRangeMake(0, count);
  CFIndex needed = 0;
  CFStringGetBytes(s, range, kCFStringEncodingUTF32LE, 0, false, NULL, 0, &needed);
  // wchar_t is UTF-32 on macOS.
  const unsigned chars = (unsigned)(needed / 4);
  wchar_t *p = dest.GetBuf(chars);
  CFIndex used = 0;
  CFStringGetBytes(s, range, kCFStringEncodingUTF32LE, 0, false, (UInt8 *)p, needed, &used);
  dest.ReleaseBuf_SetEnd((unsigned)(used / 4));
  CFRelease(s);
  return true;
}

// The hook. false = "not mine": StringConvert.cpp then decodes as UTF-8, as it always did.
static bool Apple_MultiByteToUnicode(UString &dest, const AString &src, UINT codePage)
{
  if (src.IsAscii() || CheckUTF8_AString(src))
    return false;
  UInt32 cp = codePage;
  if (codePage == CP_OEMCP)
  {
    cp = MacCodePage_Selected();
    if (cp == 0)
      cp = MacCodePage_SystemOEM();
  }
  if (cp == CP_UTF8)
    return false;
  dest.Empty();
  return MacCodePage_Decode(dest, src.Ptr(), src.Len(), cp);
}

__attribute__((constructor))
static void InstallCodePageHook()
{
  g_Apple_MultiByteToUnicode = Apple_MultiByteToUnicode;
}
