#import <Foundation/Foundation.h>

// Link-time stubs for the 0.25 engine distribution used by CI.
// The running app supplies the real 0.26 implementations in its own
// GeckoView.framework; the plugin never instantiates these classes.
@interface GeckoRuntimeBridge : NSObject
@end

@implementation GeckoRuntimeBridge
@end

@interface WebRequestErrorBridge : NSObject
@end

@implementation WebRequestErrorBridge
@end
