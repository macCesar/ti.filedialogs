#define FILEDIALOGS_FILE_TEST 1
// Include the implementation to exercise its private file operations without opening a panel.
#import "../ios/Classes/TiFiledialogsModule.m"

static void verify(NSURL *dir) {
  NSFileManager *fm = NSFileManager.defaultManager;
  NSURL *source = [dir URLByAppendingPathComponent:@"uno ñ.TXT"];
  NSURL *target = [dir URLByAppendingPathComponent:@"dest.txt"];
  NSData *first = [@"first" dataUsingEncoding:NSUTF8StringEncoding];
  NSData *second = [@"second" dataUsingEncoding:NSUTF8StringEncoding];
  NSCAssert([first writeToURL:source atomically:YES], @"write fixture");
  NSCAssert(exportFile(source, target), @"export");
  NSCAssert([[NSData dataWithContentsOfURL:target] isEqual:first], @"export contents");
  NSCAssert([second writeToURL:source atomically:YES] && exportFile(source, target), @"replace");
  NSCAssert([[NSData dataWithContentsOfURL:target] isEqual:second], @"replacement contents");
  NSCAssert([fm createDirectoryAtURL:[dir URLByAppendingPathComponent:@"nested"] withIntermediateDirectories:NO attributes:nil error:nil], @"directory");
  NSDictionary *listing = listFolder(dir);
  NSCAssert([listing[@"entries"] count] == 3 && [[listing[@"entries"] valueForKeyPath:@"@sum.isDirectory"] intValue] == 1, @"list");
  NSDictionary *files = importFiles(@"files", @[source, target], @[@"txt"]);
  NSCAssert([files[@"paths"] count] == 2 && files[@"path"] == NSNull.null && files[@"uri"] == NSNull.null, @"multiple");
  for (NSString *path in files[@"paths"]) {
    NSCAssert([[NSData dataWithContentsOfFile:path] isEqual:second], @"copy");
  }
  NSURL *batch = [[[NSURL fileURLWithPath:files[@"paths"][0]] URLByDeletingLastPathComponent] URLByDeletingLastPathComponent];
  NSCAssert([batch.lastPathComponent length] == 36 && [fm removeItemAtURL:batch error:nil], @"cleanup");
  NSDictionary *wrong = importFiles(@"file", @[source], @[@"pdf"]);
  NSCAssert([wrong[@"code"] isEqual:@"ERR_FILE_TYPE"] && ![wrong[@"paths"] count], @"filter");
  NSCAssert([failure(@"file", @"ERR_USER_CANCELLED", nil)[@"cancelled"] boolValue], @"cancel");
}

int main(void) {
  @autoreleasepool {
    NSURL *dir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSCAssert([fm createDirectoryAtURL:dir withIntermediateDirectories:NO attributes:nil error:nil], @"create fixtures");
    @try { verify(dir); }
    @finally { [fm removeItemAtURL:dir error:nil]; }
    puts("Catalyst file checks passed");
  }
  return 0;
}
