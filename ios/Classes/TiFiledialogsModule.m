#import "TiFiledialogsModule.h"
#import "KrollCallback.h"
#import "TiApp.h"
#import "TiRootViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#if TARGET_OS_MACCATALYST
// AppKit panels are available at runtime in Catalyst. Avoid linking AppKit into iOS apps.
@protocol FilePanel <NSObject>
+ (instancetype)openPanel;
+ (instancetype)savePanel;
@property BOOL canChooseFiles;
@property BOOL canChooseDirectories;
@property BOOL allowsMultipleSelection;
@property (copy) NSArray<UTType *> *allowedContentTypes;
@property (copy) NSString *nameFieldStringValue;
@property (readonly) NSURL *URL;
@property (readonly) NSArray<NSURL *> *URLs;
- (NSInteger)runModal;
@end
#endif

static NSDictionary *result(NSString *kind, NSString *code, NSArray *urls, NSArray *paths, NSArray *entries)
{
  NSArray *uris = [urls valueForKey:@"absoluteString"];
  return @{
    @"selectionType" : kind,
    @"success" : code ? @NO : @YES,
    @"cancelled" : [code isEqualToString:@"ERR_USER_CANCELLED"] ? @YES : @NO,
    @"code" : code ?: NSNull.null,
    @"uris" : uris ?: @[],
    @"paths" : paths ?: @[],
    @"uri" : uris.count == 1 ? uris.firstObject : NSNull.null,
    @"path" : paths.count == 1 ? paths.firstObject : NSNull.null,
    @"entries" : entries ?: @[]
  };
}

static NSFileCoordinator *coordinator(void)
{
  return [[NSFileCoordinator alloc] initWithFilePresenter:nil];
}

// The URLs from Files may point at iCloud or a third-party provider.
static BOOL readURL(NSURL *url, BOOL (^reader)(NSURL *))
{
  BOOL scoped = [url startAccessingSecurityScopedResource];
  __block BOOL ok = NO;
  [coordinator() coordinateReadingItemAtURL:url
                                    options:0
                                      error:nil
                                 byAccessor:^(NSURL *local) {
                                   ok = reader(local);
                                 }];
  if (scoped)
    [url stopAccessingSecurityScopedResource];
  return ok;
}

static NSDictionary *listFolder(NSURL *url)
{
  NSMutableArray *entries = [NSMutableArray array];
  BOOL ok = readURL(url, ^BOOL(NSURL *local) {
    NSArray *children = [NSFileManager.defaultManager contentsOfDirectoryAtURL:local includingPropertiesForKeys:@[ NSURLIsDirectoryKey ] options:0 error:nil];
    for (NSURL *child in children) {
      NSNumber *directory = nil;
      if (![child getResourceValue:&directory forKey:NSURLIsDirectoryKey error:nil])
        return NO;
      [entries addObject:@{@"name" : child.lastPathComponent,
        @"isDirectory" : directory.boolValue ? @YES : @NO}];
    }
    return children != nil;
  });
  return ok ? result(@"list", nil, @[ url ], nil, entries) : result(@"list", @"ERR_IO", nil, nil, nil);
}

static NSDictionary *importFiles(NSString *kind, NSArray *urls, NSArray *extensions)
{
  NSFileManager *fm = NSFileManager.defaultManager;
  NSURL *cache = [fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
  NSURL *batch = [cache URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
  NSMutableArray *paths = [NSMutableArray array];
  for (NSURL *url in urls) {
    NSString *code = nil;
    if (extensions.count && ![extensions containsObject:url.pathExtension.lowercaseString]) {
      code = @"ERR_FILE_TYPE";
    } else {
      NSURL *dir = [batch URLByAppendingPathComponent:@(paths.count).stringValue isDirectory:YES];
      NSURL *file = [dir URLByAppendingPathComponent:url.lastPathComponent];
      BOOL ok = readURL(url, ^BOOL(NSURL *local) {
        NSNumber *regular = nil;
        return [local getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] && regular.boolValue &&
            [fm createDirectoryAtURL:dir
                withIntermediateDirectories:YES
                                 attributes:nil
                                      error:nil]
            &&
            [fm copyItemAtURL:local
                        toURL:file
                        error:nil];
      });
      if (ok)
        [paths addObject:file.path];
      else
        code = @"ERR_IO";
    }
    if (code) {
      [fm removeItemAtURL:batch error:nil];
      return result(kind, code, nil, nil, nil);
    }
  }
  return result(kind, nil, urls, paths, nil);
}

#if TARGET_OS_MACCATALYST
static BOOL exportFile(NSURL *source, NSURL *target)
{
  if ([source.URLByStandardizingPath isEqual:target.URLByStandardizingPath])
    return YES;
  NSFileManager *fm = NSFileManager.defaultManager;
  __block BOOL ok = NO;
  [coordinator() coordinateWritingItemAtURL:target
                                    options:NSFileCoordinatorWritingForReplacing
                                      error:nil
                                 byAccessor:^(NSURL *destination) {
                                   if (![fm fileExistsAtPath:destination.path]) {
                                     ok = [fm copyItemAtURL:source toURL:destination error:nil];
                                     return;
                                   }
                                   NSURL *work = [fm URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask appropriateForURL:destination create:YES error:nil];
                                   if (!work)
                                     return;
                                   NSURL *temp = [work URLByAppendingPathComponent:source.lastPathComponent];
                                   ok = [fm copyItemAtURL:source toURL:temp error:nil] &&
                                       [fm replaceItemAtURL:destination
                                              withItemAtURL:temp
                                             backupItemName:nil
                                                    options:0
                                           resultingItemURL:nil
                                                      error:nil];
                                   [fm removeItemAtURL:work error:nil];
                                 }];
  return ok;
}
#endif

@interface TiFiledialogsModule () <UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate>
@property (strong) KrollCallback *callback;
@property (copy) NSString *kind;
@property (copy) NSArray *extensions;
@property (strong) NSURL *source;
@property (strong) NSURL *folder;
@property (strong) UIDocumentPickerViewController *picker;
@end

@implementation TiFiledialogsModule
- (id)moduleGUID
{
  return @"9a40670e-dd69-425f-90b3-f74f8687d7b9";
}
- (NSString *)moduleId
{
  return @"ti.filedialogs";
}

- (void)pickFolder:(id)args
{
  [self start:@"folder" args:args];
}
- (void)pickFile:(id)args
{
  [self start:@"file" args:args];
}
- (void)pickFiles:(id)args
{
  [self start:@"files" args:args];
}
- (void)openDocument:(id)args
{
  [self start:@"document" args:args];
}
- (void)openDocuments:(id)args
{
  [self start:@"documents" args:args];
}
- (void)saveFile:(id)args
{
  [self start:@"save" args:args];
}
- (void)listFolder:(id)args
{
  [self start:@"list" args:args];
}

- (void)finish:(NSDictionary *)response
{
  KrollCallback *callback = self.callback;
  self.callback = nil;
  self.picker = nil;
  self.source = nil;
  self.extensions = nil;
  [callback callAsync:@[ response ] thisObject:nil];
}

- (void)fail:(NSString *)code
{
  [self finish:result(self.kind, code, nil, nil, nil)];
}

- (void)start:(NSString *)kind args:(NSArray *)args
{
  if (![args isKindOfClass:NSArray.class] || ![args.lastObject isKindOfClass:KrollCallback.class]) {
    [NSException raise:NSInvalidArgumentException format:@"A callback is required"];
    return;
  }
  KrollCallback *callback = args.lastObject;
  id options = args.firstObject;
  dispatch_async(dispatch_get_main_queue(), ^{
    if (self.callback) {
      [callback callAsync:@[ result(kind, @"ERR_BUSY", nil, nil, nil) ] thisObject:nil];
      return;
    }
    self.callback = callback;
    self.kind = kind;
    if (![options isKindOfClass:NSDictionary.class]) {
      [self fail:@"ERR_INVALID_OPTIONS"];
      return;
    }
    [self prepare:options];
  });
}

- (void)prepare:(NSDictionary *)options
{
  if ([self.kind isEqualToString:@"list"]) {
    if (![self.folder.absoluteString isEqual:options[@"uri"]]) {
      [self fail:@"ERR_INVALID_OPTIONS"];
      return;
    }
    [self process:@[ self.folder ]];
    return;
  }
  BOOL folder = [self.kind isEqualToString:@"folder"];
  BOOL multiple = [self.kind isEqualToString:@"files"] || [self.kind isEqualToString:@"documents"];
  NSMutableArray *types = [NSMutableArray array];
  if ([self.kind isEqualToString:@"save"]) {
    NSString *path = options[@"sourcePath"];
    if (![path isKindOfClass:NSString.class]) {
      [self fail:@"ERR_INVALID_OPTIONS"];
      return;
    }
    if ([path hasPrefix:@"file://"])
      path = [NSURL URLWithString:path].path;
    BOOL dir;
    if (!path.isAbsolutePath || ![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&dir] || dir || ![NSFileManager.defaultManager isReadableFileAtPath:path]) {
      [self fail:@"ERR_INVALID_SOURCE"];
      return;
    }
    self.source = [NSURL fileURLWithPath:path];
  } else if (!folder && options[@"allowedExtensions"]) {
    NSArray *values = options[@"allowedExtensions"];
    if (![values isKindOfClass:NSArray.class] || !values.count) {
      [self fail:@"ERR_INVALID_OPTIONS"];
      return;
    }
    NSMutableArray *extensions = [NSMutableArray array];
    for (NSString *value in values) {
      if (![value isKindOfClass:NSString.class] || !value.length ||
          [value rangeOfString:@"[^a-zA-Z0-9_-]"
                       options:NSRegularExpressionSearch]
                  .location
              != NSNotFound) {
        [self fail:@"ERR_INVALID_OPTIONS"];
        return;
      }
      [extensions addObject:value.lowercaseString];
      UTType *type = [UTType typeWithFilenameExtension:value.lowercaseString];
      [types addObject:type ?: UTTypeData];
    }
    self.extensions = extensions;
  }
  [self presentTypes:types folder:folder multiple:multiple];
}

- (void)presentTypes:(NSArray *)types folder:(BOOL)folder multiple:(BOOL)multiple
{
#if TARGET_OS_MACCATALYST
  Class<FilePanel> factory = NSClassFromString(self.source ? @"NSSavePanel" : @"NSOpenPanel");
  if (![factory respondsToSelector:self.source ? @selector(savePanel) : @selector(openPanel)]) {
    [self fail:@"ERR_UNAVAILABLE"];
    return;
  }
  id<FilePanel> panel = self.source ? [factory savePanel] : [factory openPanel];
  if (self.source) {
    panel.nameFieldStringValue = self.source.lastPathComponent;
  } else {
    panel.canChooseFiles = !folder;
    panel.canChooseDirectories = folder;
    panel.allowsMultipleSelection = multiple;
    if (types.count)
      panel.allowedContentTypes = types;
  }
  if ([panel runModal] != 1) {
    [self fail:@"ERR_USER_CANCELLED"];
    return;
  }
  [self process:self.source ? (panel.URL ? @[ panel.URL ] : @[]) : panel.URLs];
#else
  UIViewController *host = [[TiApp controller] topPresentedController];
  if (!host.view.window || host.isBeingDismissed || host.presentedViewController) {
    [self fail:@"ERR_UNAVAILABLE"];
    return;
  }
  if (self.source) {
    self.picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[ self.source ] asCopy:YES];
  } else {
    NSArray *allowed = folder ? @[ UTTypeFolder ] : (types.count ? types : @[ UTTypeData ]);
    self.picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:allowed asCopy:NO];
    self.picker.allowsMultipleSelection = multiple;
  }
  self.picker.delegate = self;
  self.picker.presentationController.delegate = self;
  [host presentViewController:self.picker animated:YES completion:nil];
#endif
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller
{
  if (controller == self.picker)
    [self fail:@"ERR_USER_CANCELLED"];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)controller
{
  if (controller.presentedViewController == self.picker)
    [self fail:@"ERR_USER_CANCELLED"];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
  if (controller != self.picker)
    return;
  self.picker = nil;
  [self process:urls];
}

- (void)process:(NSArray *)urls
{
  if (!urls.count) {
    [self fail:@"ERR_NO_SELECTION"];
    return;
  }
  if ([self.kind isEqualToString:@"folder"]) {
    self.folder = urls.firstObject;
    [self finish:result(self.kind, nil, urls, nil, nil)];
    return;
  }
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    NSDictionary *response;
    if (self.source) {
      // UIKit has already exported a copy. AppKit only chose the destination.
      BOOL ok = YES;
#if TARGET_OS_MACCATALYST
      ok = exportFile(self.source, urls.firstObject);
#endif
      response = result(self.kind, ok ? nil : @"ERR_IO", ok ? urls : nil, nil, nil);
    } else if ([self.kind isEqualToString:@"list"]) {
      response = listFolder(urls.firstObject);
    } else {
      response = importFiles(self.kind, urls, self.extensions);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      [self finish:response];
    });
  });
}
@end
