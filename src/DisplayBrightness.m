#import "DisplayBrightness.h"
#import "HiDPIManager.h"
#import <IOKit/IOKitLib.h>
#import <dlfcn.h>
#import <os/log.h>

#define BLog(fmt, ...) os_log(OS_LOG_DEFAULT, "%{public}s", [[NSString stringWithFormat:(fmt), ##__VA_ARGS__] UTF8String])

// ---- Private IOKit API for the I2C bus of displays on Apple Silicon ----
// Loaded at run time so the app still links and runs where it is missing.
typedef CFTypeRef IOAVServiceRef;
typedef IOAVServiceRef (*IOAVServiceCreateWithServiceFn)(CFAllocatorRef, io_service_t);
typedef IOReturn (*IOAVServiceReadI2CFn)(IOAVServiceRef, uint32_t chipAddress, uint32_t offset, void *buffer, uint32_t length);
typedef IOReturn (*IOAVServiceWriteI2CFn)(IOAVServiceRef, uint32_t chipAddress, uint32_t dataAddress, void *buffer, uint32_t length);

static IOAVServiceCreateWithServiceFn sCreate;
static IOAVServiceReadI2CFn sRead;
static IOAVServiceWriteI2CFn sWrite;

// DDC/CI over I2C: the display listens at 0x37; 0x51 is the host's address.
static const uint32_t kDDCChipAddress = 0x37;
static const uint32_t kDDCDataAddress = 0x51;
static const uint8_t kVCPBrightness = 0x10;
static const uint8_t kVCPContrast = 0x12;

static NSString * const kSoftwareLevelsKey = @"CrisplineSoftwareBrightness";
static const double kSoftwareMinimum = 0.15; // never dim all the way to black

/// What is known about one display.
@interface BrightnessState : NSObject
@property (nonatomic) BrightnessMethod method;
@property (nonatomic) NSInteger brightness;
@property (nonatomic) NSInteger contrast;
@property (nonatomic) NSInteger maxBrightness;
@property (nonatomic) NSInteger maxContrast;
@end
@implementation BrightnessState
- (instancetype)init {
    if ((self = [super init])) { _brightness = -1; _contrast = -1; _maxBrightness = 100; _maxContrast = 100; }
    return self;
}
@end

@implementation DisplayBrightness {
    dispatch_queue_t _queue;                                   // all I2C traffic, one message at a time
    NSMutableDictionary<NSString *, id> *_services;            // display key -> IOAVServiceRef
    NSMutableDictionary<NSString *, NSNumber *> *_entryIDs;    // display key -> registry entry ID of its service
    NSMutableDictionary<NSString *, BrightnessState *> *_states; // display key -> state
    NSMutableDictionary<NSString *, NSNumber *> *_pendingWrites; // "key/vcp" -> value waiting to be sent
    NSMutableSet<NSString *> *_writesInFlight;
}

+ (instancetype)shared {
    static DisplayBrightness *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (iokit) {
            sCreate = (IOAVServiceCreateWithServiceFn)dlsym(iokit, "IOAVServiceCreateWithService");
            sRead = (IOAVServiceReadI2CFn)dlsym(iokit, "IOAVServiceReadI2C");
            sWrite = (IOAVServiceWriteI2CFn)dlsym(iokit, "IOAVServiceWriteI2C");
        }
        instance = [DisplayBrightness new];
    });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("io.github.tikacrazy.crispline.ddc", DISPATCH_QUEUE_SERIAL);
        _services = [NSMutableDictionary dictionary];
        _entryIDs = [NSMutableDictionary dictionary];
        _states = [NSMutableDictionary dictionary];
        _pendingWrites = [NSMutableDictionary dictionary];
        _writesInFlight = [NSMutableSet set];
        [self refreshDisplays];
    }
    return self;
}

#pragma mark - Finding the I2C service of each display

/// Walks the I/O Registry. Each framebuffer node carries the attributes of its display, and the
/// next DCPAVServiceProxy below it is that display's I2C service.
- (void)refreshDisplays {
    if (!sCreate) return;
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    NSMutableDictionary *foundIDs = [NSMutableDictionary dictionary];
    io_iterator_t it = 0;
    if (IORegistryEntryCreateIterator(IORegistryGetRootEntry(kIOMainPortDefault), kIOServicePlane,
                                      kIORegistryIterateRecursively, &it) != KERN_SUCCESS) return;
    NSDictionary *product = nil;
    io_object_t entry;
    while ((entry = IOIteratorNext(it))) {
        io_name_t cls;
        IOObjectGetClass(entry, cls);
        if (!strcmp(cls, "IOMobileFramebufferShim") || !strcmp(cls, "AppleCLCD2")) {
            CFTypeRef attrs = IORegistryEntryCreateCFProperty(entry, CFSTR("DisplayAttributes"), kCFAllocatorDefault, 0);
            NSDictionary *a = attrs ? CFBridgingRelease(attrs) : nil;
            product = [a isKindOfClass:[NSDictionary class]] ? a[@"ProductAttributes"] : nil;
        } else if (!strcmp(cls, "DCPAVServiceProxy")) {
            CFTypeRef loc = IORegistryEntryCreateCFProperty(entry, CFSTR("Location"), kCFAllocatorDefault, 0);
            NSString *location = loc ? CFBridgingRelease(loc) : nil;
            if ([location isEqual:@"External"] && product) {
                NSString *key = [NSString stringWithFormat:@"%u-%u-%u",
                                 [product[@"LegacyManufacturerID"] unsignedIntValue],
                                 [product[@"ProductID"] unsignedIntValue],
                                 [product[@"SerialNumber"] unsignedIntValue]];
                uint64_t entryID = 0;
                IORegistryEntryGetRegistryEntryID(entry, &entryID);
                foundIDs[key] = @(entryID);
                if ([_entryIDs[key] isEqual:@(entryID)] && _services[key]) {
                    found[key] = _services[key]; // same service as before
                } else {
                    IOAVServiceRef svc = sCreate(kCFAllocatorDefault, entry);
                    if (svc) found[key] = CFBridgingRelease(svc);
                }
            }
            product = nil;
        }
        IOObjectRelease(entry);
    }
    IOObjectRelease(it);

    // Forget what we knew about displays whose service changed (replugged or moved to another port).
    for (NSString *key in _states.allKeys) {
        if (![_entryIDs[key] isEqual:foundIDs[key]]) [_states removeObjectForKey:key];
    }
    _services = found;
    _entryIDs = foundIDs;
}

- (NSString *)keyFor:(CGDirectDisplayID)display {
    return [HiDPIManager keyForDisplay:display];
}

- (BrightnessState *)stateFor:(CGDirectDisplayID)display {
    NSString *key = [self keyFor:display];
    BrightnessState *s = _states[key];
    if (!s) { s = [BrightnessState new]; _states[key] = s; }
    return s;
}

#pragma mark - DDC messages (called on _queue)

static BOOL DDCRead(IOAVServiceRef svc, uint8_t code, NSInteger *current, NSInteger *maximum) {
    for (int attempt = 0; attempt < 3; attempt++) {
        uint8_t request[4] = {0x82, 0x01, code, 0};
        request[3] = 0x6E ^ kDDCDataAddress ^ request[0] ^ request[1] ^ request[2];
        if (sWrite(svc, kDDCChipAddress, kDDCDataAddress, request, sizeof request) == kIOReturnSuccess) {
            usleep(50000); // the display needs a moment before it answers
            uint8_t reply[12] = {0};
            if (sRead(svc, kDDCChipAddress, kDDCDataAddress, reply, sizeof reply) == kIOReturnSuccess &&
                reply[2] == 0x02 && reply[3] == 0x00 && reply[4] == code) {
                *maximum = (reply[6] << 8) | reply[7];
                *current = (reply[8] << 8) | reply[9];
                return *maximum > 0;
            }
        }
        usleep(40000);
    }
    return NO;
}

static BOOL DDCWrite(IOAVServiceRef svc, uint8_t code, NSInteger value) {
    uint8_t data[6] = {0x84, 0x03, code, (uint8_t)(value >> 8), (uint8_t)(value & 0xFF), 0};
    data[5] = 0x6E ^ kDDCDataAddress ^ data[0] ^ data[1] ^ data[2] ^ data[3] ^ data[4];
    for (int attempt = 0; attempt < 2; attempt++) {
        if (sWrite(svc, kDDCChipAddress, kDDCDataAddress, data, sizeof data) == kIOReturnSuccess) return YES;
        usleep(20000);
    }
    return NO;
}

#pragma mark - Public API

- (BrightnessMethod)methodForDisplay:(CGDirectDisplayID)display {
    return [self stateFor:display].method;
}

- (NSInteger)brightnessForDisplay:(CGDirectDisplayID)display {
    BrightnessState *s = [self stateFor:display];
    if (s.method == BrightnessMethodSoftware) return [self softwareLevelFor:display];
    if (s.brightness < 0) return -1;
    return lround((double)s.brightness * 100 / MAX(1, s.maxBrightness));
}

- (NSInteger)contrastForDisplay:(CGDirectDisplayID)display {
    BrightnessState *s = [self stateFor:display];
    if (s.method != BrightnessMethodHardware || s.contrast < 0) return -1;
    return lround((double)s.contrast * 100 / MAX(1, s.maxContrast));
}

- (void)loadDisplay:(CGDirectDisplayID)display completion:(void (^)(void))completion {
    BrightnessState *state = [self stateFor:display];
    id svc = _services[[self keyFor:display]];
    if (!svc || !sRead || !sWrite) {
        state.method = BrightnessMethodSoftware;
        if (completion) completion();
        return;
    }
    dispatch_async(_queue, ^{
        IOAVServiceRef ref = (__bridge IOAVServiceRef)svc;
        NSInteger b = -1, bMax = 0, c = -1, cMax = 0;
        BOOL ok = DDCRead(ref, kVCPBrightness, &b, &bMax);
        BOOL contrastOK = ok && DDCRead(ref, kVCPContrast, &c, &cMax);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                state.method = BrightnessMethodHardware;
                state.brightness = b; state.maxBrightness = bMax;
                if (contrastOK) { state.contrast = c; state.maxContrast = cMax; }
            } else if (state.method == BrightnessMethodUnknown) {
                state.method = BrightnessMethodSoftware;
                BLog(@"Display %u doesn't answer DDC/CI; using software dimming", display);
            }
            if (completion) completion();
        });
    });
}

- (void)setBrightness:(NSInteger)value forDisplay:(CGDirectDisplayID)display {
    value = MAX(0, MIN(100, value));
    BrightnessState *s = [self stateFor:display];
    if (s.method == BrightnessMethodHardware) {
        s.brightness = lround((double)value * s.maxBrightness / 100);
        [self queueWrite:kVCPBrightness value:s.brightness display:display];
    } else {
        s.method = BrightnessMethodSoftware;
        [self setSoftwareLevel:value forDisplay:display];
    }
}

- (void)setContrast:(NSInteger)value forDisplay:(CGDirectDisplayID)display {
    BrightnessState *s = [self stateFor:display];
    if (s.method != BrightnessMethodHardware || s.contrast < 0) return;
    s.contrast = lround((double)MAX(0, MIN(100, value)) * s.maxContrast / 100);
    [self queueWrite:kVCPContrast value:s.contrast display:display];
}

/// Keeps only the newest value per display and setting, and sends one message at a time.
- (void)queueWrite:(uint8_t)code value:(NSInteger)value display:(CGDirectDisplayID)display {
    NSString *key = [self keyFor:display];
    id svc = _services[key];
    if (!svc) return;
    NSString *slot = [NSString stringWithFormat:@"%@/%u", key, code];
    _pendingWrites[slot] = @(value);
    if ([_writesInFlight containsObject:slot]) return;
    [_writesInFlight addObject:slot];
    [self sendNextWriteForSlot:slot service:svc code:code];
}

- (void)sendNextWriteForSlot:(NSString *)slot service:(id)svc code:(uint8_t)code {
    NSNumber *value = _pendingWrites[slot];
    if (!value) { [_writesInFlight removeObject:slot]; return; }
    [_pendingWrites removeObjectForKey:slot];
    dispatch_async(_queue, ^{
        DDCWrite((__bridge IOAVServiceRef)svc, code, value.integerValue);
        usleep(30000); // give the display time to apply it before the next message
        dispatch_async(dispatch_get_main_queue(), ^{ [self sendNextWriteForSlot:slot service:svc code:code]; });
    });
}

#pragma mark - Software dimming

- (NSInteger)softwareLevelFor:(CGDirectDisplayID)display {
    NSNumber *n = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kSoftwareLevelsKey][[self keyFor:display]];
    return n ? n.integerValue : 100;
}

- (void)setSoftwareLevel:(NSInteger)value forDisplay:(CGDirectDisplayID)display {
    NSMutableDictionary *levels = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:kSoftwareLevelsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (value >= 100) [levels removeObjectForKey:[self keyFor:display]];
    else levels[[self keyFor:display]] = @(value);
    [[NSUserDefaults standardUserDefaults] setObject:levels forKey:kSoftwareLevelsKey];
    [self applySoftwareLevel:value toDisplay:display];
}

- (void)applySoftwareLevel:(NSInteger)value toDisplay:(CGDirectDisplayID)display {
    if (value >= 100) {
        // Back to the display's normal colors
        CGDisplayRestoreColorSyncSettings();
        [self reapplySoftwareDimmingExcept:display];
        return;
    }
    float top = (float)(kSoftwareMinimum + (1.0 - kSoftwareMinimum) * value / 100.0);
    CGSetDisplayTransferByFormula(display, 0, top, 1, 0, top, 1, 0, top, 1);
}

- (void)reapplySoftwareDimmingExcept:(CGDirectDisplayID)skip {
    for (NSNumber *n in [HiDPIManager physicalDisplays]) {
        CGDirectDisplayID d = n.unsignedIntValue;
        if (d == skip || [self stateFor:d].method == BrightnessMethodHardware) continue;
        NSInteger level = [self softwareLevelFor:d];
        if (level < 100) [self applySoftwareLevel:level toDisplay:d];
    }
}

- (void)reapplySoftwareDimming {
    [self reapplySoftwareDimmingExcept:kCGNullDirectDisplay];
}

- (void)restoreAllSoftwareDimming {
    CGDisplayRestoreColorSyncSettings();
}

@end
