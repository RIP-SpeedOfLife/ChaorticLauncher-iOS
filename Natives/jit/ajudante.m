// Ajudante que liga o JIT: um processo nao consegue depurar a si mesmo, entao o app pede a este aqui.
#import <Foundation/Foundation.h>
#include <dlfcn.h>

@interface ChaosJITHelper : NSObject <NSExtensionRequestHandling>
@end

@implementation ChaosJITHelper
- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context {
    NSDictionary *ask = ((NSExtensionItem *)context.inputItems.firstObject).userInfo;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = [self enable:ask];
        NSLog(@"[ChaosJIT] helper: %@", error ?: @"ok");
        NSExtensionItem *answer = [NSExtensionItem new];
        answer.userInfo = error ? @{@"error": error} : @{};
        [context completeRequestReturningItems:@[answer] completionHandler:nil];
    });
}

- (NSString *)enable:(NSDictionary *)ask {
    NSString *frameworks = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"../../Frameworks/libchaosjit.dylib"];
    void *lib = dlopen(frameworks.stringByStandardizingPath.UTF8String, RTLD_NOW);
    if (!lib) return @(dlerror());
    char *(*enable)(int, const char *, const char *, const char *, int) = dlsym(lib, "chaos_jit_enable");
    if (!enable) return @"libchaosjit";
    if (![ask[@"pid"] intValue] || ![ask[@"pairing"] isKindOfClass:NSData.class] || !ask[@"script"]) return @"bad request";

    // O arquivo de pareamento so fica aqui enquanto e usado
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if (![ask[@"pairing"] writeToFile:file options:NSDataWritingAtomic error:nil]) return @"temp file";
    NSString *cache = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"StikJIT"];
    char *error = enable([ask[@"pid"] intValue], file.UTF8String, cache.UTF8String, [ask[@"script"] UTF8String], [ask[@"force"] boolValue]);
    [NSFileManager.defaultManager removeItemAtPath:file error:nil];
    if (!error) return nil;
    NSString *text = @(error);
    free(error);
    return text;
}
@end
