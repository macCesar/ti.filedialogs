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
  TFDFileAccess *access = [TFDFileAccess new];
  NSDictionary *files = [access open:@[source, target] kind:@"files" extensions:@[@"txt"]];
  NSArray *originals = @[source.path, target.path];
  NSCAssert([files[@"paths"] isEqual:originals] && files[@"path"] == NSNull.null && files[@"uri"] == NSNull.null, @"multiple originals");
  NSDictionary *one = [[TFDFileAccess new] open:@[source] kind:@"document" extensions:@[@"txt"]];
  NSCAssert([one[@"path"] isEqual:source.path] && [one[@"uri"] isEqual:source.absoluteString] &&
            [one[@"fileName"] isEqual:source.lastPathComponent] && [one[@"extension"] isEqual:@"TXT"], @"original metadata");
  NSCAssert([first writeToFile:one[@"path"] atomically:NO] && [[NSData dataWithContentsOfURL:source] isEqual:first], @"edit original");
  NSCAssert([[NSData dataWithContentsOfURL:target] isEqual:second], @"other selection unchanged");
  NSDictionary *written = writeFile(source, @"ñ");
  NSCAssert([written[@"success"] boolValue] && [written[@"uri"] isEqual:source.absoluteString] &&
            [[NSData dataWithContentsOfURL:source] isEqual:[@"ñ" dataUsingEncoding:NSUTF8StringEncoding]], @"shorter UTF-8 text");
  NSCAssert([writeFile(source, @"")[@"success"] boolValue] && [NSData dataWithContentsOfURL:source].length == 0, @"truncate to zero");
  NSDictionary *wrong = [[TFDFileAccess new] open:@[source] kind:@"file" extensions:@[@"pdf"]];
  NSCAssert([wrong[@"code"] isEqual:@"ERR_FILE_TYPE"] && ![wrong[@"paths"] count], @"filter");
  for (NSURL *invalid in @[dir, [dir URLByAppendingPathComponent:@"missing.txt"]]) {
    NSDictionary *partial = [[TFDFileAccess new] open:@[source, invalid] kind:@"documents" extensions:nil];
    NSCAssert([partial[@"code"] isEqual:@"ERR_IO"] && ![partial[@"paths"] count] && ![partial[@"uris"] count], @"all or nothing");
  }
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
