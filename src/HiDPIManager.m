#import "HiDPIManager.h"
#import "Localization.h"
#import <os/log.h>

#define TDLog(fmt, ...) os_log(OS_LOG_DEFAULT, "%{public}s", [[NSString stringWithFormat:(fmt), ##__VA_ARGS__] UTF8String])

// ---- Private CoreGraphics API (macOS 11+), the same kind BetterDisplay and DeskPad use ----
// The classes are never referenced by name (that would fail to link); they are created through NSClassFromString.
@interface CGVirtualDisplayDescriptor : NSObject
@property (retain, nonatomic) dispatch_queue_t queue;
@property (retain, nonatomic) NSString *name;
@property (nonatomic) unsigned int maxPixelsHigh;
@property (nonatomic) unsigned int maxPixelsWide;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) unsigned int serialNum;
@property (nonatomic) unsigned int productID;
@property (nonatomic) unsigned int vendorID;
@property (copy, nonatomic) void (^terminationHandler)(id, id);
@property (nonatomic) unsigned int serialNumber;              // macOS 14+
@property (nonatomic) CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint; // macOS 14+
@end

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property (retain, nonatomic) NSArray *modes;
@property (nonatomic) unsigned int hiDPI;
@end

@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property (readonly, nonatomic) unsigned int displayID;
@end
// -------------------------------------------------------------------------------------

static const unsigned int kOurVendorID = 0x434C; // "CL"
static const double kMaxCandidateFraction = 0.9;

@implementation HiDPIManager {
    CGVirtualDisplay *_virtualDisplay;
    CGSize _activeSize;
    NSUInteger _generation; // bumped on every enable/disable to cancel older pending waits
}

#pragma mark - Display info

+ (NSString *)keyForDisplay:(CGDirectDisplayID)d {
    return [NSString stringWithFormat:@"%u-%u-%u", CGDisplayVendorNumber(d), CGDisplayModelNumber(d), CGDisplaySerialNumber(d)];
}

+ (BOOL)isOurVirtualDisplay:(CGDirectDisplayID)d {
    return CGDisplayVendorNumber(d) == kOurVendorID;
}

+ (NSArray<NSNumber *> *)physicalDisplays {
    CGDirectDisplayID ids[16]; uint32_t n = 0;
    if (CGGetOnlineDisplayList(16, ids, &n) != kCGErrorSuccess) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (uint32_t i = 0; i < n; i++) {
        if ([self isOurVirtualDisplay:ids[i]]) continue;
        if (CGDisplayIsBuiltin(ids[i])) continue; // a MacBook's own screen is already HiDPI
        [out addObject:@(ids[i])];
    }
    return out;
}

+ (NSArray *)allModesOfDisplay:(CGDirectDisplayID)d {
    NSDictionary *opts = @{(__bridge id)kCGDisplayShowDuplicateLowResolutionModes: @YES};
    return CFBridgingRelease(CGDisplayCopyAllDisplayModes(d, (__bridge CFDictionaryRef)opts)) ?: @[];
}

+ (CGSize)nativePixelSizeOfDisplay:(CGDirectDisplayID)d {
    size_t w = 0, h = 0;
    for (id m in [self allModesOfDisplay:d]) {
        CGDisplayModeRef r = (__bridge CGDisplayModeRef)m;
        size_t pw = CGDisplayModeGetPixelWidth(r), ph = CGDisplayModeGetPixelHeight(r);
        if (pw * ph > w * h) { w = pw; h = ph; }
    }
    return CGSizeMake(w, h);
}

+ (NSString *)nameOfDisplay:(CGDirectDisplayID)d {
    NSString *name = nil;
    for (NSScreen *s in NSScreen.screens) {
        if ([s.deviceDescription[@"NSScreenNumber"] unsignedIntValue] == d) name = s.localizedName;
    }
    CGSize px = [self nativePixelSizeOfDisplay:d];
    if (name.length == 0) name = L(@"External Display");
    return [NSString stringWithFormat:@"%@ (%.0f×%.0f)", name, px.width, px.height];
}

static long gcdl(long a, long b) { while (b) { long t = a % b; a = b; b = t; } return a; }

+ (NSArray<NSValue *> *)candidateSizesForDisplay:(CGDirectDisplayID)d {
    CGSize px = [self nativePixelSizeOfDisplay:d];
    long W = (long)px.width, H = (long)px.height;
    if (W <= 0 || H <= 0) return @[];
    long g = gcdl(W, H), uw = W / g, uh = H / g;
    // Step size that keeps width and height even and at the right aspect ratio
    long step = uw; while (step < 8 || (step / uw * uh) % 2) step *= 2;
    long stepH = step / uw * uh;
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSet];
    double fractions[] = {0.5, 0.55, 0.6, 0.625, 0.6667, 0.7, 0.75, 0.8, 0.85, kMaxCandidateFraction};
    for (int i = 0; i < (int)(sizeof(fractions) / sizeof(double)); i++) {
        long k = lround(W * fractions[i] / step);
        long w = k * step, h = k * stepH;
        if (w < 640 || w * 2 > 8192 || h * 2 > 8192) continue;
        [set addObject:[NSValue valueWithSize:NSMakeSize(w, h)]];
    }
    return set.array;
}

#pragma mark - Lifecycle

- (instancetype)initWithPhysicalDisplay:(CGDirectDisplayID)displayID {
    if ((self = [super init])) _physicalID = displayID;
    return self;
}

- (void)dealloc { [self disable]; }

- (CGDirectDisplayID)virtualID { return _virtualDisplay ? _virtualDisplay.displayID : kCGNullDirectDisplay; }
- (CGSize)activeSize { return _activeSize; }
- (BOOL)isActive { return _virtualDisplay != nil; }

#pragma mark - Enable / disable

- (void)enableWithLogicalSize:(CGSize)size completion:(void (^)(BOOL ok, NSString *error))completion {
    [self disable];
    void (^fail)(NSString *) = ^(NSString *msg) { if (completion) completion(NO, msg); };

    Class descClass = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class displayClass = NSClassFromString(@"CGVirtualDisplay");
    Class settingsClass = NSClassFromString(@"CGVirtualDisplaySettings");
    Class modeClass = NSClassFromString(@"CGVirtualDisplayMode");
    if (!descClass || !displayClass || !settingsClass || !modeClass) { fail(L(@"This version of macOS doesn't support virtual displays.")); return; }

    CGDirectDisplayID phys = _physicalID;
    NSArray<NSValue *> *sizes = [HiDPIManager candidateSizesForDisplay:phys];
    unsigned int maxW = (unsigned)size.width, maxH = (unsigned)size.height;
    for (NSValue *v in sizes) { maxW = MAX(maxW, (unsigned)v.sizeValue.width); maxH = MAX(maxH, (unsigned)v.sizeValue.height); }

    double refresh = 60;
    CGDisplayModeRef cur = CGDisplayCopyDisplayMode(phys);
    if (cur) { if (CGDisplayModeGetRefreshRate(cur) > 1) refresh = CGDisplayModeGetRefreshRate(cur); CGDisplayModeRelease(cur); }

    CGVirtualDisplayDescriptor *desc = [[descClass alloc] init];
    desc.queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    desc.name = @"Crispline HiDPI";
    desc.maxPixelsWide = maxW * 2; // the real frame is twice the logical size
    desc.maxPixelsHigh = maxH * 2;
    CGSize mm = CGDisplayScreenSize(phys);
    desc.sizeInMillimeters = (mm.width > 0) ? mm : CGSizeMake(600, 400);
    desc.vendorID = kOurVendorID;
    desc.productID = CGDisplayModelNumber(phys) & 0xFFFF;
    unsigned int serial = CGDisplaySerialNumber(phys) ?: phys;
    desc.serialNum = serial;
    if ([desc respondsToSelector:@selector(setSerialNumber:)]) desc.serialNumber = serial;
    // macOS 26 needs color primaries; use the sRGB values Chromium uses
    if ([desc respondsToSelector:@selector(setWhitePoint:)]) {
        desc.whitePoint = CGPointMake(0.3125, 0.3291);
        desc.redPrimary = CGPointMake(0.6797, 0.3203);
        desc.greenPrimary = CGPointMake(0.2559, 0.6983);
        desc.bluePrimary = CGPointMake(0.1494, 0.0557);
    }
    desc.terminationHandler = ^(id a, id b) { TDLog(@"The system removed the virtual display"); };

    CGVirtualDisplay *vd = [[displayClass alloc] initWithDescriptor:desc];
    if (!vd || vd.displayID == 0) { fail(L(@"Couldn't create the virtual display.")); return; }

    // With hiDPI = 1 each mode is declared at its logical size; the system adds the pixel × 2 version
    NSMutableArray *modes = [NSMutableArray array];
    [modes addObject:[[modeClass alloc] initWithWidth:(unsigned)size.width height:(unsigned)size.height refreshRate:refresh]];
    for (NSValue *v in sizes) {
        if (NSEqualSizes(v.sizeValue, size)) continue;
        [modes addObject:[[modeClass alloc] initWithWidth:(unsigned)v.sizeValue.width height:(unsigned)v.sizeValue.height refreshRate:refresh]];
    }
    CGVirtualDisplaySettings *settings = [[settingsClass alloc] init];
    settings.hiDPI = 1;
    settings.modes = modes;
    if (![vd applySettings:settings]) { fail(L(@"The virtual display refused the HiDPI settings.")); return; }
    _virtualDisplay = vd;
    _activeSize = size;
    NSUInteger generation = ++_generation;

    // Wait for the virtual display to come online with its HiDPI mode (usually under a second).
    // Don't block the main thread: the app must keep handling system events to see the new display.
    __block int tries = 0;
    __weak HiDPIManager *weakSelf = self;
    [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
        HiDPIManager *me = weakSelf;
        if (!me || me->_generation != generation || !me->_virtualDisplay) { [t invalidate]; return; }
        tries++;
        BOOL ready = CGDisplayIsOnline(me.virtualID) && [me findHiDPIModeOnVirtual] != NULL;
        if (!ready && tries < 60) return;
        [t invalidate];
        NSString *err = nil;
        if (![me applyModeAndMirror:&err]) {
            [me disable];
            fail(err);
            return;
        }
        TDLog(@"HiDPI %.0fx%.0f on for display %u (virtual %u)", size.width, size.height, phys, me.virtualID);
        if (completion) completion(YES, nil);
    }];
}

// HiDPI mode: width = size, pixels = size × 2
- (CGDisplayModeRef)findHiDPIModeIn:(NSArray *)modes {
    for (id m in modes) {
        CGDisplayModeRef r = (__bridge CGDisplayModeRef)m;
        if (CGDisplayModeGetWidth(r) == (size_t)_activeSize.width && CGDisplayModeGetPixelWidth(r) == (size_t)_activeSize.width * 2) return r;
    }
    return NULL;
}

- (CGDisplayModeRef)findHiDPIModeOnVirtual {
    return [self findHiDPIModeIn:[HiDPIManager allModesOfDisplay:self.virtualID]];
}

- (BOOL)applyModeAndMirror:(NSString **)error {
    CGDirectDisplayID vid = self.virtualID, phys = _physicalID;
    NSArray *keepAlive = [HiDPIManager allModesOfDisplay:vid];
    CGDisplayModeRef chosen = [self findHiDPIModeIn:keepAlive];
    if (!chosen) {
        for (id m in keepAlive) { CGDisplayModeRef r = (__bridge CGDisplayModeRef)m; TDLog(@"  virtual mode: %zux%zu px %zux%zu", CGDisplayModeGetWidth(r), CGDisplayModeGetHeight(r), CGDisplayModeGetPixelWidth(r), CGDisplayModeGetPixelHeight(r)); }
        if (error) *error = L(@"No HiDPI mode was found on the virtual display.");
        return NO;
    }

    CGDisplayConfigRef cfg;
    if (CGBeginDisplayConfiguration(&cfg) != kCGErrorSuccess) { if (error) *error = L(@"Couldn't open the display configuration."); return NO; }
    CGConfigureDisplayWithDisplayMode(cfg, vid, chosen, NULL);
    CGError e = CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession);
    if (e != kCGErrorSuccess) { if (error) *error = [NSString stringWithFormat:L(@"Couldn't set the HiDPI mode (error %d)."), e]; return NO; }

    // The real display shows exactly what the virtual one shows (macOS scales the double-size frame down)
    if (CGBeginDisplayConfiguration(&cfg) != kCGErrorSuccess) { if (error) *error = L(@"Couldn't open the display configuration."); return NO; }
    CGConfigureDisplayMirrorOfDisplay(cfg, phys, vid);
    e = CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession);
    if (e != kCGErrorSuccess) { if (error) *error = [NSString stringWithFormat:L(@"Couldn't mirror the display (error %d)."), e]; return NO; }
    return YES;
}

- (void)disable {
    _generation++;
    if (!_virtualDisplay) return;
    CGDirectDisplayID phys = _physicalID;
    if (CGDisplayIsOnline(phys) && CGDisplayMirrorsDisplay(phys) != kCGNullDirectDisplay) {
        CGDisplayConfigRef cfg;
        if (CGBeginDisplayConfiguration(&cfg) == kCGErrorSuccess) {
            CGConfigureDisplayMirrorOfDisplay(cfg, phys, kCGNullDirectDisplay);
            CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession);
        }
    }
    _virtualDisplay = nil; // releasing it removes the virtual display
    _activeSize = CGSizeZero;
    TDLog(@"HiDPI off for display %u", phys);
}

- (void)repairIfNeeded {
    if (!_virtualDisplay) return;
    CGDirectDisplayID vid = self.virtualID;
    if (!CGDisplayIsOnline(_physicalID)) return;
    if (!CGDisplayIsOnline(vid)) {
        [self enableWithLogicalSize:_activeSize completion:^(BOOL ok, NSString *err) {
            if (!ok) TDLog(@"Recreating the virtual display failed: %@", err);
        }];
        return;
    }
    if (CGDisplayMirrorsDisplay(_physicalID) != vid) {
        NSString *err = nil;
        if (![self applyModeAndMirror:&err]) TDLog(@"Reattaching the mirror failed: %@", err);
        else TDLog(@"Reattached the mirror for display %u", _physicalID);
    }
}

@end
