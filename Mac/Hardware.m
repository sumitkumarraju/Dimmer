#import "Hardware.h"
#import <dlfcn.h>

@protocol KeyboardClient
- (NSArray<NSNumber *> *)copyKeyboardBacklightIDs;
- (float)brightnessForKeyboard:(uint64_t)keyboard;
- (BOOL)setBrightness:(float)level forKeyboard:(uint64_t)keyboard;
- (BOOL)isKeyboardBuiltIn:(uint64_t)keyboard;
@end

static id<KeyboardClient> keyboard(NSNumber **number) {
    static id client;
    if (!client) {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY);
        client = [NSClassFromString(@"KeyboardBrightnessClient") new];
    }
    if (![client respondsToSelector:@selector(copyKeyboardBacklightIDs)] ||
        ![client respondsToSelector:@selector(brightnessForKeyboard:)] ||
        ![client respondsToSelector:@selector(setBrightness:forKeyboard:)] ||
        ![client respondsToSelector:@selector(isKeyboardBuiltIn:)]) return nil;
    for (NSNumber *n in [client copyKeyboardBacklightIDs]) {
        if ([client isKeyboardBuiltIn:n.unsignedLongLongValue]) {
            *number = n;
            return client;
        }
    }
    return nil;
}

int keyLight(void) {
    NSNumber *n = nil;
    id<KeyboardClient> client = keyboard(&n);
    return client ? (int)lroundf([client brightnessForKeyboard:n.unsignedLongLongValue] * 100) : -1;
}
BOOL setKeyLight(int percent) {
    NSNumber *n = nil;
    id<KeyboardClient> client = keyboard(&n);
    return [client setBrightness:percent/100.f forKeyboard:n.unsignedLongLongValue];
}

static void *lookup(const char *symbol) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY | RTLD_GLOBAL);
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL);
    });
    return dlsym(RTLD_DEFAULT, symbol);
}

int panelLight(CGDirectDisplayID screen) {
    int (*get)(CGDirectDisplayID,float*) = lookup("DisplayServicesGetBrightness");
    float v = -1;
    return get && !get(screen,&v) && isfinite(v) ? (int)lroundf(v*100) : -1;
}
BOOL setPanelLight(CGDirectDisplayID screen, int percent) {
    int (*set)(CGDirectDisplayID,float) = lookup("DisplayServicesSetBrightness");
    return set && !set(screen,percent/100.f);
}

BOOL canSwitch(void) { return lookup("CGSConfigureDisplayEnabled") != NULL; }
BOOL switchPanel(CGDirectDisplayID screen, BOOL enabled) {
    CGError (*configure)(CGDisplayConfigRef, CGDirectDisplayID, bool) = lookup("CGSConfigureDisplayEnabled");
    CGDisplayConfigRef config = NULL;
    if (!configure || CGBeginDisplayConfiguration(&config)) return NO;
    if (configure(config, screen, enabled)) {
        CGCancelDisplayConfiguration(config);
        return NO;
    }
    return CGCompleteDisplayConfiguration(config, kCGConfigureForSession) == kCGErrorSuccess;
}
