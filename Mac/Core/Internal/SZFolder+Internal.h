// SZFolder+Internal.h -- ObjC++-only constructors and raw access shared by the bridge.

#ifndef SZ_FOLDER_INTERNAL_H
#define SZ_FOLDER_INTERNAL_H

#import "SZFolder.h"
#import "SZArchiveOpener.h"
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
                tempDirectory:(nullable NSString *)tempDirectory;
/// Every folder of the archive reports itself here (held weakly).
- (void)registerFolder:(SZFolder *)folder;
/// Runs one updating call of the engine on a folder of this archive. An update re-opens the archive
/// and frees the listing every engine folder object points into, and CommonUpdateOperation
/// (ArchiveFolderOut.cpp) corrects only the folder that ran it, so all SZFolder objects of the
/// archive are bound again by name afterwards, whether the call succeeded or not.
/// Called by the thread that owns the archive's folders.
- (HRESULT)performUpdate:(HRESULT (NS_NOESCAPE ^)(void))update;
@end

NS_ASSUME_NONNULL_END

#endif
