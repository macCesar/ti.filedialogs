#import "TiFiledialogsModule.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Exercise the compiled Catalyst slice without presenting modal dialogs.
@interface TestPanel : NSObject
@property(copy) NSString *title;
@property(copy) NSString *prompt;
@property(copy) NSString *nameFieldStringValue;
@property(copy) NSURL *directoryURL;
@property BOOL showsHiddenFiles;
@property BOOL canCreateDirectories;
@property BOOL canChooseFiles;
@property BOOL canChooseDirectories;
@property BOOL resolvesAliases;
@property BOOL allowsMultipleSelection;
@property(copy) NSArray<UTType *> *allowedContentTypes;
@property(copy) NSArray<NSURL *> *URLs;
@property(copy) NSURL *URL;
@property NSInteger response;
@end

@implementation TestPanel
- (NSInteger)runModal {
  NSCAssert(NSThread.isMainThread, @"Modal dialog on a worker thread");
  return self.response;
}
@end

@interface TestModule : TiFiledialogsModule
@property(strong) TestPanel *panel;
@end

@implementation TestModule
- (id)createPanelForSaving:(BOOL)saving {
  return self.panel;
}
@end

static void verify(void) {
  TestModule *module = [TestModule new];
  TestPanel *panel = [TestPanel new];
  module.panel = panel;
  panel.response = 1;
  panel.URL = [NSURL fileURLWithPath:@"/tmp/check.txt"];
  panel.URLs = @[ panel.URL ];
  NSDictionary *result = [module pickFiles:@[ @{@"allowMultiple" : @NO} ]];
  NSCAssert(result[@"success"] == (__bridge id)kCFBooleanTrue,
            @"Success must be a JavaScript boolean");
  NSCAssert(!panel.allowsMultipleSelection &&
                [result[@"path"] isEqual:panel.URL.path],
            @"Single pickFiles");
  panel.URLs = @[ panel.URL, [NSURL fileURLWithPath:@"/tmp/next.txt"] ];
  result = [module openDocuments:@[ @{@"allowMultiple" : @NO} ]];
  NSCAssert(panel.allowsMultipleSelection && [result[@"paths"] count] == 2 &&
                result[@"path"] == NSNull.null,
            @"Multiple documents");
  [module pickFile:@[
    @{@"allowedContentTypes" : @"public.image", @"allowedExtensions" : @"txt"}
  ]];
  NSCAssert([panel.allowedContentTypes isEqual:@[ UTTypeImage ]],
            @"Content type priority");
  [module openDocument:@[ @{
            @"allowedContentTypes" : @"com.invalid.never.registered",
            @"allowedExtensions" : @" .txt "
          } ]];
  NSCAssert([panel.allowedContentTypes.firstObject.preferredFilenameExtension
                isEqual:@"txt"],
            @"Extension fallback");
  result = [module saveFile:@[ @{@"defaultExtension" : @".custompanels"} ]];
  NSCAssert([panel.allowedContentTypes.firstObject.preferredFilenameExtension
                isEqual:@"custompanels"] &&
                [result[@"success"] boolValue],
            @"Custom save extension");
  [module saveFile:@[
    @{@"allowedContentTypes" : @"public.image", @"defaultExtension" : @"txt"}
  ]];
  NSCAssert([panel.allowedContentTypes isEqual:@[ UTTypeImage ]],
            @"Save type priority");
  result = [module pickFile:@[
    @{@"allowedContentTypes" : @"com.invalid.never.registered"}
  ]];
  NSCAssert(result[@"success"] == (__bridge id)kCFBooleanFalse,
            @"Failure must be a JavaScript boolean");
  NSCAssert([result[@"code"] isEqual:@"ERR_INVALID_OPTIONS"],
            @"Unusable filter");
  panel.URLs = @[];
  result = [module pickFolder:nil];
  NSCAssert(panel.canChooseDirectories && !panel.canChooseFiles &&
                [result[@"code"] isEqual:@"ERR_NO_SELECTION"],
            @"Empty folder selection");
  NSFileManager *fm = NSFileManager.defaultManager;
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
  NSCAssert([fm createDirectoryAtPath:dir
                withIntermediateDirectories:YES
                                 attributes:nil
                                      error:nil],
            @"fixture directory");
  @try {
    NSURL *folder = [NSURL fileURLWithPath:dir isDirectory:YES];
    panel.URLs = @[ folder ];
    result = [module pickFolder:@[ @{
                       @"directoryURL" : dir,
                       @"title" : @"Folder",
                       @"prompt" : @"Select",
                       @"showHiddenFiles" : @1,
                       @"canCreateDirectories" : @0
                     } ]];
    NSCAssert([result[@"path"] isEqual:folder.path] &&
                  [result[@"uri"] isEqual:folder.absoluteString],
              @"original folder");
    NSCAssert([panel.directoryURL isEqual:folder] &&
                  [panel.title isEqual:@"Folder"] &&
                  [panel.prompt isEqual:@"Select"] && panel.showsHiddenFiles &&
                  !panel.canCreateDirectories,
              @"panel options");

    NSURL *file = [folder URLByAppendingPathComponent:@"check.txt"];
    panel.URL = file;
    result = [module saveFile:@[
      @{@"defaultName" : @"check.txt", @"defaultExtension" : @".txt"}
    ]];
    NSCAssert([panel.nameFieldStringValue isEqual:@"check.txt"] &&
                  [result[@"path"] isEqual:file.path],
              @"save destination");
    NSCAssert(![fm fileExistsAtPath:file.path],
              @"saveFile must not create a file");
    NSData *before = [@"before" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *after = [@"after" dataUsingEncoding:NSUTF8StringEncoding];
    NSCAssert([before writeToFile:result[@"path"] atomically:YES],
              @"write through selected destination");
    panel.URLs = @[ file ];
    result = [module openDocument:@[
      @{@"allowedExtensions" : @".txt",
        @"resolvesAliases" : @0}
    ]];
    NSCAssert(!panel.resolvesAliases &&
                  [result[@"fileName"] isEqual:@"check.txt"] &&
                  [result[@"extension"] isEqual:@"txt"],
              @"metadata");
    NSCAssert([after writeToFile:result[@"path"] atomically:YES] &&
                  [[NSData dataWithContentsOfURL:file] isEqual:after],
              @"edit original");
    result = [module pickFile:nil];
    NSCAssert([result[@"path"] isEqual:file.path] &&
                  [result[@"paths"] isEqual:@[ file.path ]],
              @"original file");
    [module saveFile:nil];
    NSCAssert([[NSData dataWithContentsOfURL:file] isEqual:after],
              @"choosing a destination must not overwrite");
  } @finally {
    [fm removeItemAtPath:dir error:nil];
  }
  panel.response = 0;
  result = [module saveFile:nil];
  NSCAssert([result[@"cancelled"] boolValue] &&
                [result[@"canceled"] boolValue] &&
                [result[@"code"] isEqual:@"ERR_USER_CANCELLED"],
            @"Cancellation");
}

int main(void) {
  @autoreleasepool {
    verify();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
      verify();
      puts("Catalyst panel checks passed on main and worker threads");
      exit(0);
    });
    [NSRunLoop.mainRunLoop
        runUntilDate:[NSDate dateWithTimeIntervalSinceNow:10]];
    return 1;
  }
}
