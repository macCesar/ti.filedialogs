#import "TiModule.h"

@interface TiFiledialogsModule : TiModule
- (id)pickFolder:(id)args;
- (id)pickFile:(id)args;
- (id)pickFiles:(id)args;
- (id)openDocument:(id)args;
- (id)openDocuments:(id)args;
- (id)saveFile:(id)args;

- (void)writeFile:(id)args;
- (void)listFolder:(id)args;
@end
