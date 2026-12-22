// SZFolder+Internal.h -- ObjC++-only constructors and raw access shared by the bridge.

#ifndef SZ_FOLDER_INTERNAL_H
#define SZ_FOLDER_INTERNAL_H

#import "SZFolder.h"
#import "SZArchiveOpener.h"
#import "SZExtractor.h"
#import "SZLang.h"
#include <sys/stat.h>
#include "SZEngine.h"

NS_ASSUME_NONNULL_BEGIN

@interface SZFolder ()
/// Wraps a raw folder in the right subclass (by kpidType). Does not load items.
+ (SZFolder *)folderWithRawFolder:(IFolderFolder *)folder archive:(nullable SZArchive *)archive;
- (instancetype)initWithRawFolder:(IFolderFolder *)folder archive:(nullable SZArchive *)archive NS_DESIGNATED_INITIALIZER;
/// Never kept across an update of the archive: the folder gets a new one (`performUpdate:`).
@property (nonatomic, readonly) IFolderFolder *rawFolder;
/// The folder names from the archive's root down to this folder; empty for the root.
- (NSArray<NSString *> *)namesFromArchiveRoot;
/// Points this object at the folder `names` leads to below `root`, or the nearest one above it that
/// still exists, and loads its items. `root` is this folder's alone. NULL: the archive is not open any more, the folder is empty.
- (void)rebindFromRoot:(nullable IFolderFolder *)root names:(NSArray<NSString *> *)names;
/// The item's path in its archive, whether the folder shows the flat view or not.
- (NSString *)sz_archivePathOfItemAtIndex:(NSInteger)index;
/// The file at that path. NSNotFound when there is none, or more than one (an archive may hold two).
- (NSInteger)sz_indexOfOnlyFileAtArchivePath:(NSString *)path;
/// The same right after an update from a file: of several items of that path, the only one with the
/// size and date in `attributes`, read before the update (the file may be saved again while it runs).
- (NSInteger)sz_indexOfFileAtArchivePath:(NSString *)path
                   writtenWithAttributes:(nullable NSDictionary<NSFileAttributeKey, id> *)attributes;
@end

@interface SZArcProps ()
- (instancetype)initWithRawProps:(IFolderArcProps *)props;
@end

@interface SZPropertyInfo ()
- (instancetype)initWithPropID:(SZPropID)propID varType:(SZVarType)varType handlerName:(nullable NSString *)name;
- (instancetype)initWithPropID:(SZPropID)propID varType:(SZVarType)varType handlerName:(nullable NSString *)name isRaw:(BOOL)isRaw;
@end

@interface SZArchive ()
- (instancetype)initWithAgent:(IInFolderArchive *)agent
                    agentSpec:(CAgent *)agentSpec
                 openCallback:(IArchiveOpenCallback *)openCallback
                     inStream:(nullable IInStream *)inStream
                         path:(NSString *)path
                         type:(NSString *)type
                  outerFolder:(nullable SZFolder *)outerFolder
               outerItemIndex:(NSInteger)outerItemIndex
                tempDirectory:(nullable NSString *)tempDirectory
                         file:(nullable const struct stat *)file;     // the archive's own file, before the open
/// The file at `path` is not the one this archive read, or wrote last. NO when it cannot be told.
@property (nonatomic, readonly) BOOL fileWasChangedByOthers;
/// The file at `path` is this archive's as it is now. Called right before the engine reads it, so that
/// a change made while it reads counts as one by others.
- (void)recordFile;
/// Every folder of the archive reports itself here (held weakly).
- (void)registerFolder:(SZFolder *)folder;
/// Runs one updating call of the engine on a folder of this archive. An update re-opens the archive
/// and frees the listing every engine folder object points into, and CommonUpdateOperation
/// (ArchiveFolderOut.cpp) corrects only the folder that ran it, so all SZFolder objects of the
/// archive are bound again by name afterwards, whether the call succeeded or not.
/// Called by the thread that owns the archive's folders. `beganToMove`, asked afterwards: the engine
/// got as far as putting the new archive into place, for which it closes the old one. A call that
/// ended before that leaves the listing as it was, and `updateCount` with it.
- (HRESULT)performUpdate:(HRESULT (NS_NOESCAPE ^)(void))update
             beganToMove:(BOOL (NS_NOESCAPE ^)(void))beganToMove;
@end

/// Texts of the macOS port about items edited in an open archive: LangMac/<code>.txt, else `english`.
enum {
  SZEditTextArchiveChanged = 9990,
  SZEditTextItemGone = 9991,
  SZEditTextItemAmbiguous = 9992,       // also used by PanelViewController.runFolderOperation
};
static inline NSString *SZEditText(uint32_t langID, NSString *english)
{
  return [SZLang.shared stringForID:langID fallback:english];
}

@interface SZTempOpen ()
/// IFolderOperations::CopyFromFile of `filePath` into the item at `archivePath` in `folder`'s archive.
/// `recordedIndex` in `folder` is used while the archive's `updateCount` is still `recordedCount`.
/// After that the item is looked up by its path, provided the path was the item's alone
/// (`wasUnique`), and refused when it is gone or there are two of it now.
+ (BOOL)updateItemAtArchivePath:(nullable NSString *)archivePath
                       itemName:(NSString *)itemName
                  recordedIndex:(NSInteger)recorded
                  recordedCount:(NSInteger)recordedCount
                      wasUnique:(BOOL)wasUnique
                       ofFolder:(SZFolder *)folder
                   fromFilePath:(NSString *)filePath
                       progress:(nullable id<SZProgressDelegate>)progress
                          error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END

#endif
