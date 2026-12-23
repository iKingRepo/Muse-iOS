#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dispatch/dispatch.h>

// Implemented in Swift. Must run synchronously here, before GeckoRuntime.main
// has a chance to open its in-memory cookie service.
extern void muse_apply_pending_restore_boot(void);

__attribute__((constructor)) void muse_tweak_ctor(void) {
    muse_apply_pending_restore_boot();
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
