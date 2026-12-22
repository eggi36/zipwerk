// SZStreamTar.mm -- see SZStreamTar.h (quicklook scope).
//
//   caller thread                          worker thread
//   -------------                          -------------
//   outer = CreateInArchive(gzip ...)
//   outer->Open(file)
//   tar = CreateInArchive(tar)
//   tar->OpenSeq(binder.in)    <--pipe--   outer->Extract(item 0) -> GetStream() = binder.out
//   tar->GetProperty(i, ...)  (reads one header, skipping the previous item's data)
//   ... until E_INVALIDARG (end of archive), an error, `entry` says stop, or checkBreak
//   after the end of the archive: reads the pipe to its end, for the outer level's CRC
//   release binder.in  -> CloseRead: the writer's next Write returns "writing was cut"
//                                          Extract returns; the callback drops binder.out
//   join
//
// Nothing touches the disk but the read of `path`.

#import "SZStreamTar.h"

#import "SZCodecs.h"
#import "SZError.h"
#import "SZLang.h"
#import "Internal/SZBridgeUtils.h"

#include <atomic>
#include <thread>

#pragma push_macro("BOOL")
#undef BOOL
#define BOOL SZ_ENGINE_BOOL
#include "../../CPP/7zip/Common/FileStreams.h"
#include "../../CPP/7zip/Common/StreamBinder.h"
#pragma pop_macro("BOOL")

NSErrorUserInfoKey const SZStreamTarEveryEntryReadKey = @"SZStreamTarEveryEntryRead";

@interface SZStreamTarEntry ()
- (instancetype)initWithPath:(NSString *)path isDirectory:(BOOL)isDirectory size:(uint64_t)size
                    modified:(nullable NSDate *)modified modifiedText:(NSString *)modifiedText;
@end

@implementation SZStreamTarEntry
- (instancetype)initWithPath:(NSString *)path isDirectory:(BOOL)isDirectory size:(uint64_t)size
                    modified:(NSDate *)modified modifiedText:(NSString *)modifiedText
{
  if ((self = [super init]))
  {
    _path = [path copy];
    _isDirectory = isDirectory;
    _size = size;
    _modified = modified;
    _modifiedText = [modifiedText copy];
  }
  return self;
}
@end

namespace {

/// The worker's extract callback: item 0's data goes into the pipe; progress polls checkBreak.
class CPipeExtractCallback Z7_final:
  public IArchiveExtractCallback,
  public CMyUnknownImp
{
  Z7_COM_UNKNOWN_IMP_1(IArchiveExtractCallback)
  Z7_IFACE_COM7_IMP(IProgress)
  Z7_IFACE_COM7_IMP(IArchiveExtractCallback)
public:
  CMyComPtr<ISequentialOutStream> OutStream;
  BOOL (^CheckBreak)(void);
  std::atomic<bool> *Stop;
  Int32 OpRes;        ///< the outer item's operation result; read after the worker has ended

  CPipeExtractCallback(): CheckBreak(nil), Stop(NULL), OpRes(NArchive::NExtract::NOperationResult::kOK) {}

  HRESULT Poll()
  {
    if (Stop->load())
      return E_ABORT;
    if (CheckBreak && CheckBreak())
    {
      Stop->store(true);
      return E_ABORT;
    }
    return S_OK;
  }
};

Z7_COM7F_IMF(CPipeExtractCallback::SetTotal(UInt64))
{
  return Poll();
}

Z7_COM7F_IMF(CPipeExtractCallback::SetCompleted(const UInt64 *))
{
  return Poll();
}

Z7_COM7F_IMF(CPipeExtractCallback::GetStream(UInt32 index, ISequentialOutStream **outStream, Int32 askExtractMode))
{
  *outStream = NULL;
  if (index != 0 || askExtractMode != NArchive::NExtract::NAskMode::kExtract || !OutStream)
    return S_OK;
  // The one reference the writer side holds: dropping it (here or in SetOperationResult) closes
  // the pipe for writing, which is the reader's end of stream.
  *outStream = OutStream.Detach();
  return S_OK;
}

Z7_COM7F_IMF(CPipeExtractCallback::PrepareOperation(Int32))
{
  return S_OK;
}

Z7_COM7F_IMF(CPipeExtractCallback::SetOperationResult(Int32 opRes))
{
  if (OpRes == NArchive::NExtract::NOperationResult::kOK)
    OpRes = opRes;
  return S_OK;
}

/// The pipe as the tar handler reads it; keeps the start of the first header.
Z7_CLASS_IMP_NOQIB_1(
  CTarInStream
  , ISequentialInStream
)
  Byte _start[262];
  size_t _size;
public:
  CMyComPtr<ISequentialInStream> Stream;
  CTarInStream(): _size(0) {}
  bool HasTarMagic() const { return _size == sizeof(_start) && memcmp(_start + 257, "ustar", 5) == 0; }
};

Z7_COM7F_IMF(CTarInStream::Read(void *data, UInt32 size, UInt32 *processedSize))
{
  UInt32 processed = 0;
  const HRESULT res = Stream->Read(data, size, &processed);
  if (_size < sizeof(_start))
  {
    const size_t n = MyMin((size_t)processed, sizeof(_start) - _size);
    memcpy(_start + _size, data, n);
    _size += n;
  }
  if (processedSize)
    *processedSize = processed;
  return res;
}

/// What the sequential tar handler ran into (kpidErrorFlags), as an operation result.
Int32 TarError(IInArchive *tar)
{
  NWindows::NCOM::CPropVariant prop;
  if (tar->GetArchiveProperty(kpidErrorFlags, &prop) != S_OK || prop.vt != VT_UI4 || prop.ulVal == 0)
    return NArchive::NExtract::NOperationResult::kOK;
  return (prop.ulVal & kpv_ErrorFlags_UnexpectedEnd)
      ? NArchive::NExtract::NOperationResult::kUnexpectedEnd
      : NArchive::NExtract::NOperationResult::kHeadersError;
}

int FormatIndexNamed(NSString *name)
{
  if (!g_CodecsObj || name.length == 0)
    return -1;
  return g_CodecsObj->FindFormatForArchiveType(SZUStringFromNSString(name));
}

} // namespace

@implementation SZStreamTar

+ (BOOL)listTarInsideFileAtPath:(NSString *)path
                    outerFormat:(NSString *)outerFormat
                 timestampLevel:(SZTimestampLevel)level
                     checkBreak:(BOOL (^)(void))checkBreak
                          entry:(BOOL (NS_NOESCAPE ^)(SZStreamTarEntry *))entry
                          error:(NSError **)error
{
  NSError *loadError = nil;
  if (![SZCodecs loadCodecs:&loadError])
  {
    if (error) *error = loadError;
    return NO;
  }
  const int outerIndex = FormatIndexNamed(outerFormat);
  const int tarIndex = FormatIndexNamed(@"tar");
  if (outerIndex < 0 || tarIndex < 0)
  {
    if (error) *error = [SZErrors errorWithCode:SZErrorCodeUnsupported
                                        message:[NSString stringWithFormat:@"no handler for %@", outerFormat]];
    return NO;
  }

  BOOL sawTar = NO, everyEntryRead = NO;
  Int32 opRes = NArchive::NExtract::NOperationResult::kOK;
  NSString *message = nil;
  const HRESULT hr = SZRunCatching(&message, [&]() -> HRESULT
  {
    // The outer level, opened by its own handler on this thread.
    CMyComPtr<IInArchive> outer;
    RINOK(g_CodecsObj->CreateInArchive((unsigned)outerIndex, outer))
    if (!outer)
      return E_NOTIMPL;
    CInFileStream *fileSpec = new CInFileStream;
    CMyComPtr<IInStream> file = fileSpec;
    if (!fileSpec->Open(SZFStringFromNSString(path)))
      return GetLastError_noZero_HRESULT();
    const UInt64 maxCheck = (UInt64)1 << 20;
    const HRESULT openRes = outer->Open(file, &maxCheck, NULL);
    if (openRes != S_OK)
      return openRes == S_FALSE ? S_FALSE : openRes;
    UInt32 numItems = 0;
    RINOK(outer->GetNumberOfItems(&numItems))
    if (numItems < 1)
      return S_FALSE;

    // The tar level, reading sequentially from the pipe.
    CMyComPtr<IInArchive> tar;
    RINOK(g_CodecsObj->CreateInArchive((unsigned)tarIndex, tar))
    CMyComPtr<IArchiveOpenSeq> tarSeq;
    tar.QueryInterface(IID_IArchiveOpenSeq, &tarSeq);
    if (!tarSeq)
      return E_NOTIMPL;

    CStreamBinder binder;
    RINOK(binder.Create_ReInit())
    CMyComPtr<ISequentialInStream> pipeIn;
    CMyComPtr<ISequentialOutStream> pipeOut;
    binder.CreateStreams2(pipeIn, pipeOut);
    CTarInStream *tarInSpec = new CTarInStream;
    CMyComPtr<ISequentialInStream> tarIn = tarInSpec;
    tarInSpec->Stream = pipeIn;
    pipeIn.Release();

    std::atomic<bool> stop(false);
    CPipeExtractCallback *callbackSpec = new CPipeExtractCallback;
    CMyComPtr<IArchiveExtractCallback> callback = callbackSpec;
    callbackSpec->OutStream = pipeOut;
    pipeOut.Release();
    callbackSpec->CheckBreak = checkBreak;
    callbackSpec->Stop = &stop;

    IInArchive *outerRaw = outer;
    HRESULT outerRes = S_OK;     // the worker's; read after join
    std::thread writer([outerRaw, callbackSpec, &outerRes]()
    {
      try
      {
        const UInt32 index = 0;
        outerRes = outerRaw->Extract(&index, 1, 0, callbackSpec);
      }
      catch (...) { outerRes = E_FAIL; }
      // However Extract ended, the pipe is closed for writing, so the reader sees its end.
      callbackSpec->OutStream.Release();
    });

    HRESULT res = S_OK;
    Int32 tarRes = NArchive::NExtract::NOperationResult::kOK;
    bool atEnd = false, noHeader = false;
    try
    {
      res = tarSeq->OpenSeq(tarIn);
      for (UInt32 i = 0; res == S_OK; i++)
      {
        if (stop.load() || (checkBreak && checkBreak()))
        {
          stop.store(true);
          break;
        }
        NWindows::NCOM::CPropVariant pathProp;
        const HRESULT r = tar->GetProperty(i, kpidPath, &pathProp);
        if (r == E_INVALIDARG)          // CHandler::SkipTo: no more headers
        {
          const Int32 tarError = TarError(tar);
          if (i != 0)
          {
            tarRes = tarError;
            // (A stream that ends without the zero-filled end records is kUnexpectedEnd.)
            atEnd = (tarRes == NArchive::NExtract::NOperationResult::kOK);
            everyEntryRead = atEnd;
          }
          else if (tarError == NArchive::NExtract::NOperationResult::kHeadersError)
          {
            // Not worth reading on: a tar whose first header is damaged, or no tar at all.
            if (tarInSpec->HasTarMagic())
              tarRes = tarError;
            else
              res = S_FALSE;
          }
          else
          {
            // An empty tar, or a stream that ends inside the first header: cut off, if the outer
            // level says so, else no tar.
            atEnd = true;
            noHeader = tarError != NArchive::NExtract::NOperationResult::kOK;
          }
          break;
        }
        if (r != S_OK)
        {
          if (i == 0)
            res = S_FALSE;              // a stream that is not tar
          else if (r == S_FALSE)
            tarRes = NArchive::NExtract::NOperationResult::kUnexpectedEnd;
          else
            res = r;
          break;
        }
        sawTar = YES;
        NWindows::NCOM::CPropVariant dirProp, sizeProp, timeProp;
        tar->GetProperty(i, kpidIsDir, &dirProp);
        tar->GetProperty(i, kpidSize, &sizeProp);
        tar->GetProperty(i, kpidMTime, &timeProp);
        NSString *itemPath = pathProp.vt == VT_BSTR ? SZStringFromWChars(pathProp.bstrVal,
                                                      (unsigned)wcslen(pathProp.bstrVal)) : @"";
        const BOOL isDir = dirProp.vt == VT_BOOL && dirProp.boolVal != VARIANT_FALSE;
        UInt64 size = 0;
        if (sizeProp.vt == VT_UI8) size = sizeProp.uhVal.QuadPart;
        else if (sizeProp.vt == VT_UI4) size = sizeProp.ulVal;
        SZStreamTarEntry *item = [[SZStreamTarEntry alloc]
            initWithPath:itemPath isDirectory:isDir size:size
                modified:SZDateFromPropVariant(timeProp)
            modifiedText:SZDisplayStringFromPropVariant(timeProp, kpidMTime, (int)level)];
        if (!entry(item))
        {
          stop.store(true);
          break;
        }
      }
      // The outer level checks its CRC and its length at the end of its stream, which lies behind
      // the tar's last record.
      if (atEnd)
      {
        Byte buf[1 << 12];
        UInt32 processed = 0;
        do
        {
          if (stop.load() || (checkBreak && checkBreak()))
          {
            stop.store(true);
            break;
          }
          res = tarIn->Read(buf, sizeof(buf), &processed);
        }
        while (res == S_OK && processed != 0);
      }
    }
    catch (...)
    {
      stop.store(true);
      tar->Close();
      tar.Release();
      tarSeq.Release();
      tarIn.Release();
      writer.join();
      throw;
    }
    const bool stopped = stop.exchange(true);
    // Close the read side: the tar handler holds the pipe through _seqStream, and our reference
    // is the other; with both gone CBinderInStream's destructor unblocks the writer.
    tar->Close();
    tarSeq.Release();
    tar.Release();
    tarIn.Release();
    writer.join();
    outer->Close();
    if (stopped)
      return sawTar ? S_OK : res;
    // The outer level's own verdict first: a cut stream is also a cut tar. A read error or missing
    // memory there is not the archive's fault; the other codes say only that the reading stopped.
    if (callbackSpec->OpRes == NArchive::NExtract::NOperationResult::kOK && outerRes != S_OK
        && outerRes != S_FALSE && outerRes != E_ABORT && outerRes != k_My_HRESULT_WritingWasCut)
      return outerRes;
    opRes = callbackSpec->OpRes != NArchive::NExtract::NOperationResult::kOK ? callbackSpec->OpRes : tarRes;
    if (opRes != NArchive::NExtract::NOperationResult::kOK)
      return S_OK;
    if (res == S_OK && outerRes == S_FALSE)
    {
      opRes = NArchive::NExtract::NOperationResult::kDataError;
      return S_OK;
    }
    return res == S_OK && noHeader ? S_FALSE : res;
  });

  if (hr == S_OK && opRes != NArchive::NExtract::NOperationResult::kOK)
  {
    // IDS_EXTRACT_MSG_UNSUPPORTED_METHOD 3721 ... IDS_EXTRACT_MSG_WRONG_PSW_CLAIM 3729 stand in the
    // order of the operation results.
    if (error)
    {
      NSString *text = [SZLang.shared stringForID:(uint32_t)(3720 + opRes) fallback:@"Data error"];
      *error = [NSError errorWithDomain:SZErrorDomain code:SZErrorCodeEngine
                               userInfo:@{ NSLocalizedDescriptionKey: text,
                                           SZStreamTarEveryEntryReadKey: @(everyEntryRead) }];
    }
    return NO;
  }
  if (hr == S_OK)
    return YES;
  if (error)
  {
    if (hr == S_FALSE)
      *error = [SZErrors errorWithCode:SZErrorCodeNotArchive message:@"the stream is not a tar archive"];
    else
      *error = SZErrorFromHRESULT(hr, message);
  }
  return NO;
}

@end
