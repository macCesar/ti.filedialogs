#import "TiFiledialogsModule.h"
#import "KrollCallback.h"
#import "TiApp.h"
#import "TiBase.h"
#import "TiBlob.h"
#import "TiRootViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#if TARGET_OS_MACCATALYST
// AppKit panels are discovered at runtime in Catalyst. Keep their method
// signatures visible to the compiler without linking AppKit on iOS.
@protocol TFPPanel <NSObject>
+ (instancetype)openPanel;
+ (instancetype)savePanel;
@property (copy) NSString *title;
@property (copy) NSString *prompt;
@property (copy) NSURL *directoryURL;
@property BOOL showsHiddenFiles;
@property BOOL canCreateDirectories;
@property (copy) NSArray<UTType *> *allowedContentTypes;
@property BOOL resolvesAliases;
@property BOOL canChooseFiles;
@property BOOL canChooseDirectories;
@property BOOL allowsMultipleSelection;
@property (copy) NSString *nameFieldStringValue;
@property (readonly) NSURL *URL;
@property (readonly) NSArray<NSURL *> *URLs;
- (NSInteger)runModal;
@end

#endif

static NSString *trimmed(NSString *value)
{
  return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *validateOptions(NSDictionary *options)
{
  if (![options isKindOfClass:NSDictionary.class]) {
    return @"Options must be an object.";
  }
  for (NSString *key in @[ @"title", @"prompt", @"directoryURL", @"defaultName", @"defaultExtension" ]) {
    id value = options[key];
    if (value && ![value isKindOfClass:NSString.class]) {
      return [NSString stringWithFormat:@"Option '%@' must be a string.", key];
    }
  }
  for (NSString *key in @[ @"showHiddenFiles", @"canCreateDirectories", @"resolvesAliases", @"allowMultiple" ]) {
    id value = options[key];
    // Preserve the numeric 0/1 values accepted by earlier versions.
    if (value && (![value isKindOfClass:NSNumber.class] || (![value isEqual:@YES] && ![value isEqual:@NO]))) {
      return [NSString stringWithFormat:@"Option '%@' must be a boolean.", key];
    }
  }
  for (NSString *key in @[ @"allowedExtensions", @"allowedContentTypes" ]) {
    id value = options[key];
    if (!value) {
      continue;
    }
    if (![value isKindOfClass:NSArray.class] && ![value isKindOfClass:NSString.class]) {
      return [NSString stringWithFormat:@"Option '%@' must be a string or string array.", key];
    }
    for (id item in [value isKindOfClass:NSArray.class] ? value : @[ value ]) {
      if (![item isKindOfClass:NSString.class] || !trimmed(item).length) {
        return [NSString stringWithFormat:@"Option '%@' must contain only nonempty strings.", key];
      }
    }
  }
  return nil;
}

static NSArray<UTType *> *resolveTypes(id values, BOOL extensions, NSMutableArray *names)
{
  NSMutableArray *types = [NSMutableArray array];
  if (!values) {
    return types;
  }
  for (NSString *item in [values isKindOfClass:NSArray.class] ? values : @[ values ]) {
    NSString *value = trimmed(item);
    if (extensions && [value hasPrefix:@"."]) {
      value = [value substringFromIndex:1];
    }
    if (!value.length || [value hasPrefix:@"."] || [value containsString:@"/"]) {
      continue;
    }
    UTType *type = extensions ? [UTType typeWithFilenameExtension:value] : [UTType typeWithIdentifier:value];
    if (type) {
      [types addObject:type];
      [names addObject:value.lowercaseString];
    }
  }
  return types;
}

// A missing filter means unrestricted selection. An unusable filter is an error.
static NSArray<UTType *> *panelTypes(NSDictionary *options, BOOL saving, NSMutableArray *names)
{
  id contentTypes = options[@"allowedContentTypes"];
  id extensions = options[saving ? @"defaultExtension" : @"allowedExtensions"];
  NSArray *types = resolveTypes(contentTypes, NO, nil);
  if (!types.count && extensions) {
    types = resolveTypes(extensions, YES, names);
  }
  return types.count || (!extensions && !contentTypes) ? types : nil;
}

static BOOL allowsMultiple(NSString *kind, NSDictionary *options)
{
  return [kind isEqualToString:@"documents"] || ([kind isEqualToString:@"files"] && (!options[@"allowMultiple"] || [options[@"allowMultiple"] boolValue]));
}

static NSDictionary *result(NSString *kind, NSString *code, NSArray *urls, NSArray *paths, NSArray *entries, NSString *message)
{
  BOOL cancelled = [code isEqualToString:@"ERR_USER_CANCELLED"] || [code isEqualToString:@"ERR_NO_SELECTION"];
  NSString *path = paths.count == 1 ? paths.firstObject : nil;
  NSArray *uris = [urls valueForKey:@"absoluteString"];
  return @{
    @"selectionType" : kind,
    @"success" : code ? @NO : @YES,
    @"cancelled" : @(cancelled),
    @"canceled" : @(cancelled),
    @"message" : message ?: (code ?: NSNull.null),
    @"panel" : ([kind isEqualToString:@"save"] || [kind isEqualToString:@"write"]) ? @"save" : @"open",
    @"fileName" : path.lastPathComponent.length ? path.lastPathComponent : NSNull.null,
    @"extension" : path.pathExtension.length ? path.pathExtension : NSNull.null,
    @"code" : code ?: NSNull.null,
    @"uris" : uris ?: @[],
    @"paths" : paths ?: @[],
    @"uri" : uris.count == 1 ? uris.firstObject : NSNull.null,
    @"path" : path ?: NSNull.null,
    @"entries" : entries ?: @[]
  };
}

static NSDictionary *failure(NSString *kind, NSString *code, NSString *message)
{
  return result(kind, code, nil, nil, nil, message);
}

static NSFileCoordinator *coordinator(void)
{
  return [[NSFileCoordinator alloc] initWithFilePresenter:nil];
}

// The URLs from Files may point at iCloud or a third-party provider.
static BOOL readURL(NSURL *url, NSMutableArray *grants, BOOL (^reader)(NSURL *))
{
  BOOL scoped = [url startAccessingSecurityScopedResource];
  __block BOOL ok = NO;
  [coordinator() coordinateReadingItemAtURL:url
                                    options:0
                                      error:nil
                                 byAccessor:^(NSURL *local) {
                                   ok = reader(local);
                                 }];
  if (scoped) {
    if (ok && grants)
      [grants addObject:url];
    else
      [url stopAccessingSecurityScopedResource];
  }
  return ok;
}

static NSDictionary *writeFile(NSURL *url, id data)
{
  NSData *bytes = [data isKindOfClass:NSString.class] ? [data dataUsingEncoding:NSUTF8StringEncoding] : [data data];
  __block BOOL ok = NO;
  [coordinator() coordinateWritingItemAtURL:url options:NSFileCoordinatorWritingForReplacing error:nil byAccessor:^(NSURL *local) {
    ok = [bytes writeToURL:local options:NSDataWritingAtomic error:nil];
  }];
  return ok ? result(@"write", nil, @[ url ], nil, nil, nil) : failure(@"write", @"ERR_IO", nil);
}

static NSDictionary *listFolder(NSURL *url)
{
  NSMutableArray *entries = [NSMutableArray array];
  BOOL ok = readURL(url, nil, ^BOOL(NSURL *local) {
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
  return ok ? result(@"list", nil, @[ url ], nil, entries, nil) : failure(@"list", @"ERR_IO", nil);
}

#if !TARGET_OS_MACCATALYST || defined(FILEDIALOGS_FILE_TEST)
// Keep the original security-scoped URLs alive while JS uses their paths.
// Each selection owns only the grants it acquired, including on partial failure.
@interface TFDFileAccess : NSObject
- (NSDictionary *)open:(NSArray<NSURL *> *)urls kind:(NSString *)kind extensions:(NSArray *)extensions;
@end

@implementation TFDFileAccess {
  NSMutableArray<NSURL *> *_grants;
}

- (NSDictionary *)open:(NSArray<NSURL *> *)urls kind:(NSString *)kind extensions:(NSArray *)extensions
{
  if (!_grants)
    _grants = [NSMutableArray array];
  for (NSURL *url in urls) {
    if (extensions.count && ![extensions containsObject:url.pathExtension.lowercaseString])
      return failure(kind, @"ERR_FILE_TYPE", nil);
    if (!url.isFileURL || !url.path.length)
      return failure(kind, @"ERR_IO", nil);
    BOOL readable = readURL(url, _grants, ^BOOL(NSURL *local) {
      NSNumber *regular = nil;
      return [local getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] && regular.boolValue &&
          [NSFileManager.defaultManager isReadableFileAtPath:url.path];
    });
    if (!readable)
      return failure(kind, @"ERR_IO", nil);
  }
  return result(kind, nil, urls, [urls valueForKey:@"path"], nil, nil);
}

- (void)dealloc
{
  for (NSURL *url in _grants)
    [url stopAccessingSecurityScopedResource];
}
@end

#endif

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
@property (copy) NSArray<NSURL *> *files;
#if !TARGET_OS_MACCATALYST
@property (strong) TFDFileAccess *fileAccess;
#endif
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

- (KrollCallback *)callbackFromArgs:(id)args
{
  if ([args isKindOfClass:[KrollCallback class]]) {
    return (KrollCallback *)args;
  }

  if (![args isKindOfClass:[NSArray class]]) {
    return nil;
  }

  for (id entry in (NSArray *)args) {
    if ([entry isKindOfClass:[KrollCallback class]]) {
      return (KrollCallback *)entry;
    }
  }

  return nil;
}

- (id)rawOptionsFromArgs:(id)args
{
  id first = [args isKindOfClass:NSArray.class] ? [args firstObject] : args;
  if (!first || first == NSNull.null || [first isKindOfClass:KrollCallback.class]) {
    return @{};
  }
  if (![first isKindOfClass:NSDictionary.class]) {
    return first; // Report malformed options through the shared validation path.
  }
  NSMutableDictionary *options = [first mutableCopy];
  [options removeObjectsForKeys:[options allKeysForObject:NSNull.null]];
  return options;
}

#if TARGET_OS_MACCATALYST
#pragma mark Native panels

- (id<TFPPanel>)createPanelForSaving:(BOOL)saving
{
  Class<TFPPanel> factory = NSClassFromString(saving ? @"NSSavePanel" : @"NSOpenPanel");
  if (![factory respondsToSelector:saving ? @selector(savePanel) : @selector(openPanel)]) {
    return nil;
  }
  return saving ? [factory savePanel] : [factory openPanel];
}

- (NSDictionary *)runPanelForSelection:(NSString *)selection options:(NSDictionary *)options
{
  BOOL saving = [selection isEqualToString:@"save"];
  NSString *directory = trimmed(options[@"directoryURL"]);
  BOOL isDirectory = NO;
  if (directory.length && (![[NSFileManager defaultManager] fileExistsAtPath:directory isDirectory:&isDirectory] || !isDirectory)) {
    return failure(selection, @"ERR_INVALID_START_DIRECTORY", @"Option 'directoryURL' must point to an existing directory path.");
  }

  NSArray *types = panelTypes(options, saving, nil);
  if (!types) {
    return failure(selection, @"ERR_INVALID_OPTIONS", @"No usable file type or extension was provided.");
  }

  id<TFPPanel> panel = [self createPanelForSaving:saving];
  if (![panel respondsToSelector:@selector(runModal)] || (types.count && ![panel respondsToSelector:@selector(setAllowedContentTypes:)])) {
    return failure(selection, @"ERR_PANEL_UNAVAILABLE", @"The requested panel or file filter is unavailable.");
  }

  NSString *title = trimmed(options[@"title"]);
  NSString *prompt = trimmed(options[@"prompt"]);
  if (title.length) {
    panel.title = title;
  }
  if (prompt.length) {
    panel.prompt = prompt;
  }
  if (directory.length) {
    panel.directoryURL = [NSURL fileURLWithPath:directory isDirectory:YES];
  }
  if (options[@"showHiddenFiles"]) {
    panel.showsHiddenFiles = [options[@"showHiddenFiles"] boolValue];
  }
  if (options[@"canCreateDirectories"]) {
    panel.canCreateDirectories = [options[@"canCreateDirectories"] boolValue];
  }
  if (types.count) {
    panel.allowedContentTypes = types;
  }
  if (saving) {
    NSString *name = trimmed(options[@"defaultName"]);
    if (name.length) {
      panel.nameFieldStringValue = name;
    }
  } else {
    BOOL folder = [selection isEqualToString:@"folder"];
    panel.canChooseFiles = !folder;
    panel.canChooseDirectories = folder;
    panel.resolvesAliases = !options[@"resolvesAliases"] || [options[@"resolvesAliases"] boolValue];
    panel.allowsMultipleSelection = allowsMultiple(selection, options);
  }

  if ([panel runModal] != 1) { // NSModalResponseOK
    return failure(selection, @"ERR_USER_CANCELLED", @"User cancelled the panel.");
  }
  NSURL *destination = saving ? panel.URL : nil;
  NSArray *urls = saving ? (destination ? @[ destination ] : @[]) : panel.URLs;
  NSMutableArray *paths = [NSMutableArray array];
  for (NSURL *url in urls) {
    if (url.path.length) {
      [paths addObject:url.path];
    }
  }
  if (!paths.count) {
    return failure(selection, @"ERR_NO_SELECTION", saving ? @"No save path was selected." : @"No file or folder was selected.");
  }
  if ([selection isEqualToString:@"folder"]) {
    self.folder = urls.firstObject;
  } else if (!saving) {
    self.files = urls;
  }
  return result(selection, nil, urls, paths, nil, nil);
}
#endif

#pragma mark Titanium bridge

- (id)select:(NSString *)selection args:(id)args
{
  KrollCallback *callback = [self callbackFromArgs:args];
  id options = [self rawOptionsFromArgs:args];
  NSString *error = validateOptions(options);
#if TARGET_OS_MACCATALYST
  // The six original panels return the user's paths. Only an explicit sourcePath exports a file.
  BOOL exporting = !error && [selection isEqualToString:@"save"] && options[@"sourcePath"];
  if (!exporting && ![selection isEqualToString:@"list"] && ![selection isEqualToString:@"write"]) {
    NSDictionary * (^execute)(void) = ^{
      if (error)
        return failure(selection, @"ERR_INVALID_OPTIONS", error);
      if (self.callback)
        return failure(selection, @"ERR_BUSY", nil);
      return [self runPanelForSelection:selection options:options];
    };
    if (callback) {
      dispatch_async(dispatch_get_main_queue(), ^{
        [callback callAsync:@[ execute() ] thisObject:nil];
      });
      return nil;
    }
    if (NSThread.isMainThread)
      return execute();
    __block NSDictionary *response;
    TiThreadPerformOnMainThread(^{
      response = execute();
    },
        YES);
    return response;
  }
#endif
  if (!callback) {
    return failure(selection, @"ERR_INVALID_OPTIONS", @"A callback is required.");
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    if (self.callback || error) {
      NSDictionary *response = failure(selection, error ? @"ERR_INVALID_OPTIONS" : @"ERR_BUSY", error);
      [callback callAsync:@[ response ] thisObject:nil];
      return;
    }
    self.callback = callback;
    self.kind = selection;
    [self prepare:options];
  });
  return nil;
}

#pragma mark Public APIs

- (id)pickFolder:(id)args
{
  return [self select:@"folder" args:args];
}

- (id)pickFile:(id)args
{
  return [self select:@"file" args:args];
}

- (id)pickFiles:(id)args
{
  return [self select:@"files" args:args];
}

- (id)openDocument:(id)args
{
  return [self select:@"document" args:args];
}

- (id)openDocuments:(id)args
{
  return [self select:@"documents" args:args];
}

- (id)saveFile:(id)args
{
  return [self select:@"save" args:args];
}

- (void)writeFile:(id)args
{
  [self select:@"write" args:args];
}

- (void)listFolder:(id)args
{
  [self select:@"list" args:args];
}

#pragma mark Asynchronous requests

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
  [self finish:failure(self.kind, code, nil)];
}

- (void)prepare:(NSDictionary *)options
{
  if ([self.kind isEqualToString:@"write"]) {
    id data = options[@"data"];
    NSURL *target = nil;
    for (NSURL *url in self.files) {
      if ([url.absoluteString isEqual:options[@"uri"]]) {
        target = url;
        break;
      }
    }
    if (!target || (![data isKindOfClass:NSString.class] && ![data isKindOfClass:TiBlob.class])) {
      [self fail:@"ERR_INVALID_OPTIONS"];
      return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
      NSDictionary *response = writeFile(target, data);
      dispatch_async(dispatch_get_main_queue(), ^{
        [self finish:response];
      });
    });
    return;
  }
  if ([self.kind isEqualToString:@"list"]) {
    if (![self.folder.absoluteString isEqual:options[@"uri"]]) {
      [self fail:@"ERR_INVALID_OPTIONS"];
      return;
    }
    [self process:@[ self.folder ]];
    return;
  }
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
  }
#if TARGET_OS_MACCATALYST
  NSMutableDictionary *settings = [options mutableCopy];
  if (!settings[@"defaultName"])
    settings[@"defaultName"] = self.source.lastPathComponent;
  NSDictionary *destination = [self runPanelForSelection:@"save" options:settings];
  if (![destination[@"success"] boolValue]) {
    [self finish:destination];
    return;
  }
  [self process:@[ [NSURL fileURLWithPath:destination[@"path"]] ]];
#else
  BOOL folder = [self.kind isEqualToString:@"folder"];
  BOOL multiple = allowsMultiple(self.kind, options);
  NSMutableArray *extensions = [NSMutableArray array];
  NSArray *types = panelTypes(options, self.source != nil, extensions);
  if (!types) {
    [self fail:@"ERR_INVALID_OPTIONS"];
    return;
  }
  if (!folder && !self.source)
    self.extensions = extensions;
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
  NSString *directory = trimmed(options[@"directoryURL"]);
  if (directory.length) {
    self.picker.directoryURL = [NSURL fileURLWithPath:directory isDirectory:YES];
  }
  self.picker.delegate = self;
  self.picker.presentationController.delegate = self;
  [host presentViewController:self.picker animated:YES completion:nil];
#endif
}

#if !TARGET_OS_MACCATALYST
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

#endif

- (void)process:(NSArray *)urls
{
  if (!urls.count) {
    [self fail:@"ERR_NO_SELECTION"];
    return;
  }
  if ([self.kind isEqualToString:@"folder"]) {
    self.folder = urls.firstObject;
    [self finish:result(self.kind, nil, urls, nil, nil, nil)];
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
      response = result(self.kind, ok ? nil : @"ERR_IO", ok ? urls : nil, nil, nil, nil);
#if !TARGET_OS_MACCATALYST
    } else if (![self.kind isEqualToString:@"list"]) {
      TFDFileAccess *access = [TFDFileAccess new];
      response = [access open:urls kind:self.kind extensions:self.extensions];
      if ([response[@"success"] boolValue]) {
        self.fileAccess = access;
        self.files = urls;
      }
#endif
    } else {
      response = listFolder(urls.firstObject);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      [self finish:response];
    });
  });
}
@end
