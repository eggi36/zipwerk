// MacCodePage.cpp -- how names in legacy archives are read. An archive entry whose name carries no
// UTF-8 mark (a zip without the language-encoding flag, arj, lzh, cpio, an ISO without Joliet ...)
// is asked for with CP_OEMCP. Windows 7-Zip then uses the system's OEM code page (850 on a German
// Windows, 936 on a Chinese one); the POSIX build of 7-Zip decodes every name as UTF-8 and drops
// the bytes that are not, so "B\x81cher.txt" from a DOS zip became "Bcher.txt".
//
// Here, like on Windows, a name that is not valid UTF-8 is decoded with an OEM code page: the one
// that goes with the user's first preferred language, or the one picked in Options > Settings
// ("Options.ArchiveNameCodePage"; 0 = automatic). In that automatic case (CP_OEMCP) names that are
// plain ASCII or valid UTF-8 keep the UTF-8 path, so archives made on a Mac or on Linux without
// the flag still read correctly. A code page given explicitly (the zip "cp" property, -mcp=936)
// is used as given for every name, as on Windows.
//
// Installed into CPP/Common/StringConvert.cpp through the guarded hook
// g_Apple_MultiByteToUnicode (Mac/docs/upstream-patches.md).

#include <CoreFoundation/CoreFoundation.h>

#include <string.h>

#include <atomic>

#include "../../../CPP/Common/MyString.h"
#include "../../../CPP/Common/MyWindows.h"
#include "../../../CPP/Common/UTFConvert.h"

#include "MacCodePage.h"
#include "MacPrefs.h"

extern bool (*g_Apple_MultiByteToUnicode)(UString &dest, const AString &src, UINT codePage);

const char * const kMacCodePagePrefKey = "Options.ArchiveNameCodePage";

// One BCP 47 subtag, lower case, into buf; returns the position after it and its separator.
static const char *NextSubtag(const char *p, char *buf, unsigned size)
{
  unsigned n = 0;
  bool tooLong = false;  // longer than any subtag looked at: read as empty, never matches
  while (*p && *p != '-' && *p != '_')
  {
    char c = *p++;
    if (c >= 'A' && c <= 'Z')
      c = (char)(c - 'A' + 'a');
    if (n + 1 < size)
      buf[n++] = c;
    else
      tooLong = true;
  }
  buf[tooLong ? 0 : n] = 0;
  if (*p)
    p++;
  return p;
}

static bool IsAlpha(const char *s, unsigned len)
{
  unsigned i = 0;
  for (; s[i]; i++)
    if (s[i] < 'a' || s[i] > 'z')
      return false;
  return i == len;
}

static bool IsDigits(const char *s, unsigned len)
{
  unsigned i = 0;
  for (; s[i]; i++)
    if (s[i] < '0' || s[i] > '9')
      return false;
  return i == len;
}

UInt32 MacCodePage_ForLanguage(const char *lang)
{
  if (!lang || !*lang)
    return 437;
  // BCP 47: language ["-" script] ["-" region] ...: "zh-Hans-TW" is zh / hans / tw, "sr-Latn" is
  // sr / latn, "zh-HK" is zh / - / hk. ("_" as in "zh_TW" is accepted as a separator too.)
  char primary[9], script[9] = "", region[9] = "", sub[9];
  const char *p = NextSubtag(lang, primary, sizeof(primary));
  if (*p)
  {
    p = NextSubtag(p, sub, sizeof(sub));
    if (IsAlpha(sub, 4))
    {
      memcpy(script, sub, sizeof(sub));
      if (*p)
        p = NextSubtag(p, sub, sizeof(sub));
      else
        sub[0] = 0;
    }
    if (IsAlpha(sub, 2) || IsDigits(sub, 3))
      memcpy(region, sub, sizeof(sub));
  }

  if (strcmp(primary, "zh") == 0)
  {
    // The script decides: Traditional is Big5 (950), Simplified GBK (936). Without a script the
    // regions that write Traditional (Taiwan, Hong Kong, Macau) are Big5.
    if (strcmp(script, "hant") == 0)
      return 950;
    if (script[0] == 0
        && (strcmp(region, "tw") == 0 || strcmp(region, "hk") == 0 || strcmp(region, "mo") == 0))
      return 950;
    return 936;
  }
  if (strcmp(primary, "en") == 0)
  {
    // 437 in the United States and a few more; British, Australian, Canadian ... Windows use 850.
    static const char * const k437[] = { "", "us", "in", "my", "ph", "sg", "za", "zw" };
    for (size_t i = 0; i < sizeof(k437) / sizeof(k437[0]); i++)
      if (strcmp(region, k437[i]) == 0)
        return 437;
    return 850;
  }
  // Languages written in two scripts: the script subtag wins over the language's usual one.
  // Windows' LOCALE_IDEFAULTCODEPAGE: sr-Latn / bs-Latn 852, sr-Cyrl / bs-Cyrl 855 (the South
  // Slavic Cyrillic OEM page), az-Cyrl / uz-Cyrl 866, az-Latn / uz-Latn 857.
  if (strcmp(script, "latn") == 0)
  {
    if (strcmp(primary, "sr") == 0 || strcmp(primary, "bs") == 0)
      return 852;
    if (strcmp(primary, "az") == 0 || strcmp(primary, "uz") == 0)
      return 857;
  }
  if (strcmp(script, "cyrl") == 0)
  {
    if (strcmp(primary, "sr") == 0 || strcmp(primary, "bs") == 0)
      return 855;
    if (strcmp(primary, "az") == 0 || strcmp(primary, "uz") == 0)
      return 866;
  }

  // Without a script subtag the language's usual script, as macOS names it ("sr" is Cyrillic,
  // "bs", "az" and "uz" are Latin).
  static const struct { const char *lang; UInt32 cp; } kTable[] =
  {
    { "ja", 932 }, { "ko", 949 }, { "th", 874 }, { "vi", 1258 },
    { "el", 737 }, { "he", 862 }, { "iw", 862 },
    { "ar", 720 }, { "fa", 720 }, { "ur", 720 },
    { "tr", 857 }, { "az", 857 }, { "uz", 857 },
    { "et", 775 }, { "lt", 775 }, { "lv", 775 },
    { "ru", 866 }, { "uk", 866 }, { "be", 866 }, { "bg", 866 }, { "mk", 866 },
    { "sr", 855 }, { "kk", 866 }, { "ky", 866 }, { "tt", 866 },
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
  return 437;   // every language without an OEM code page of its own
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

static UInt32 ReadSelected()
{
  UInt32 v = 0;
  if (!NMacPrefs::GetUInt32(kMacCodePagePrefKey, v))
    return 0;
  return (v == CP_UTF8 || MacCodePage_IsSupported(v)) ? v : 0;
}

// The preference is asked for once per non-UTF-8 name, so it is cached: the high half of the
// word is NMacPrefs::ChangeCount() when the low half was read. Any write through NMacPrefs (the
// Settings page, a test) and every archive open (MacCodePage_Invalidate, for a change made by
// another process) make the next call read it again. Lock-free: two threads that both find the
// cache stale both read the preference, and a value read before a change is stored under the
// old count, so it is never taken for the new one.
static std::atomic<UInt64> g_SelectedCache(0);

UInt32 MacCodePage_Selected()
{
  const UInt32 count = NMacPrefs::ChangeCount();
  const UInt64 cached = g_SelectedCache.load(std::memory_order_acquire);
  if ((UInt32)(cached >> 32) == count)
    return (UInt32)cached;
  const UInt32 v = ReadSelected();
  g_SelectedCache.store(((UInt64)count << 32) | v, std::memory_order_release);
  return v;
}

void MacCodePage_Invalidate()
{
  NMacPrefs::NoteExternalChange();
}

// CFString takes all bytes or none. As Windows, only what the code page lacks is replaced (U+FFFD),
// so the rest of the name stays readable.
static CFStringRef DecodeInPieces(const UInt8 *bytes, unsigned len, CFStringEncoding enc)
{
  CFMutableStringRef out = CFStringCreateMutable(kCFAllocatorDefault, 0);
  if (!out)
    return NULL;
  for (unsigned pos = 0; pos < len;)
  {
    CFStringRef piece = NULL;
    unsigned size = 1;
    for (; size <= 4 && size <= len - pos; size++)     // the longest character (GB 18030) has 4 bytes
    {
      piece = CFStringCreateWithBytes(kCFAllocatorDefault, bytes + pos, (CFIndex)size, enc, false);
      if (piece)
        break;
    }
    if (piece)
    {
      CFStringAppend(out, piece);
      CFRelease(piece);
      pos += size;
    }
    else
    {
      static const UniChar kReplacement = 0xFFFD;
      CFStringAppendCharacters(out, &kReplacement, 1);
      pos++;
    }
  }
  return out;
}

bool MacCodePage_Decode(UString &dest, const char *bytes, unsigned len, UInt32 codePage)
{
  const CFStringEncoding enc = EncodingFor(codePage);
  if (enc == kCFStringEncodingInvalidId)
    return false;
  CFStringRef s = CFStringCreateWithBytes(kCFAllocatorDefault, (const UInt8 *)bytes, (CFIndex)len, enc, false);
  if (!s)
    s = DecodeInPieces((const UInt8 *)bytes, len, enc);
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
  UInt32 cp = codePage;
  if (codePage == CP_OEMCP)
  {
    // Automatic (the archive says nothing about its names): ASCII and valid UTF-8 stay UTF-8,
    // which is what a Mac or Linux zipper without the UTF-8 flag wrote.
    if (src.IsAscii() || CheckUTF8_AString(src))
      return false;
    cp = MacCodePage_Selected();
    if (cp == 0)
      cp = MacCodePage_SystemOEM();
  }
  // An explicit code page (-mcp=1252, the zip "cp" property) is used as given, also for bytes
  // that happen to be valid UTF-8: C3 A9 is "Ã©" in 1252, as on Windows.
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
