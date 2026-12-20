#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dispatch/dispatch.h>

__attribute__((constructor)) static void muse_tweak_ctor(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class cls = NSClassFromString(@"MuseTweakEntry");
        if (!cls) {
            NSLog(@"[MuseTweak] MuseTweakEntry class not found");
            return;
        }
        SEL sel = sel_registerName("start");
        typedef void (*MuseStartFn)(id, SEL);
        ((MuseStartFn)objc_msgSend)((id)cls, sel);
    });
}
