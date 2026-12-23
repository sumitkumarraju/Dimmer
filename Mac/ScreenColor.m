#import "Hardware.h"
#import <dlfcn.h>

typedef struct {
    BOOL active,enabled,available;
    int mode;
    int schedule[4];
    uint64_t flags;
    BOOL extra;
    uint8_t reserved[128];
} NightState;

@protocol ToneDriver
- (BOOL)supported;
- (BOOL)enabled;
- (BOOL)setEnabled:(BOOL)state;
- (BOOL)getBlueLightStatus:(NightState *)status;
- (BOOL)getStrength:(float *)strength;
- (BOOL)setStrength:(float)amount commit:(BOOL)commit;
@end

static id tone, night;
static int (*getAuto)(CGDirectDisplayID,bool *);
static int (*changeAuto)(CGDirectDisplayID,bool);
static void prepareScreenControls(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        void *services=dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",RTLD_LAZY);
        if(services) {
            getAuto=dlsym(services,"DisplayServicesAmbientLightCompensationEnabled");
            changeAuto=dlsym(services,"DisplayServicesEnableAmbientLightCompensation");
        }
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness",RTLD_LAZY);
        tone=[NSClassFromString(@"CBTrueToneClient") new];
        night=[NSClassFromString(@"CBBlueLightClient") new];
    });
}
int readColorControl(CGDirectDisplayID screen,int option) {
    prepareScreenControls();
    if (option==1) {
        uint32_t enabled=0;
        return getAuto && changeAuto && getAuto(screen,(bool *)&enabled)==0 ? (enabled != 0) : -1;
    }
    id client=option==2?tone:night;
    if (![client respondsToSelector:@selector(supported)] || ![(id<ToneDriver>)client supported] ||
        ![client respondsToSelector:@selector(setEnabled:)]) return -1;
    if (option==2 && [client respondsToSelector:@selector(enabled)]) return [(id<ToneDriver>)client enabled] ? 1:0;
    if (option==3 && [client respondsToSelector:@selector(getBlueLightStatus:)]) {
        NightState status={};
        if ([(id<ToneDriver>)client getBlueLightStatus:&status]) return status.enabled ? 1:0;
    }
    if (option==4 && [client respondsToSelector:@selector(getStrength:)] && [client respondsToSelector:@selector(setStrength:commit:)]) {
        float amount=0;
        if ([(id<ToneDriver>)client getStrength:&amount] && isfinite(amount) && amount>=0 && amount<=1)
            return (int)roundf(amount*100);
    }
    return -1;
}
BOOL setColorControl(CGDirectDisplayID screen,int option,int value) {
    if (readColorControl(screen,option)<0 || value<0 || value>(option==4?100:1)) return NO;
    if (option==1) return changeAuto && changeAuto(screen,value!=0)==0;
    if (option==2 || option==3) return [(id<ToneDriver>)(option==2?tone:night) setEnabled:value!=0];
    if (option==4) return [(id<ToneDriver>)night setStrength:value/100.f commit:YES];
    return NO;
}
