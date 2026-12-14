#import <Cocoa/Cocoa.h>

/// Turns on HiDPI for one external display. It creates a virtual HiDPI display with a frame
/// twice the chosen size, then makes the real display mirror it. macOS draws at double
/// resolution and scales down to the display's real resolution, so text is sharper than
/// with the regular scaled modes.
@interface HiDPIManager : NSObject

/// Stable key for a display (vendor-model-serial), used to save its setting.
+ (NSString *)keyForDisplay:(CGDirectDisplayID)displayID;
/// External displays that are connected (Crispline's own virtual displays are skipped).
+ (NSArray<NSNumber *> *)physicalDisplays;
/// Largest real resolution (in pixels) of the display.
+ (CGSize)nativePixelSizeOfDisplay:(CGDirectDisplayID)displayID;
/// Readable display name with its resolution.
+ (NSString *)nameOfDisplay:(CGDirectDisplayID)displayID;
/// "Looks like" (logical) sizes with the display's aspect ratio, smallest first.
+ (NSArray<NSValue *> *)candidateSizesForDisplay:(CGDirectDisplayID)displayID;
/// Whether the display is a virtual display created by Crispline.
+ (BOOL)isOurVirtualDisplay:(CGDirectDisplayID)displayID;

- (instancetype)initWithPhysicalDisplay:(CGDirectDisplayID)displayID;

@property (nonatomic, readonly) CGDirectDisplayID physicalID;
@property (nonatomic, readonly) CGDirectDisplayID virtualID;
@property (nonatomic, readonly) CGSize activeSize;   // logical size in use; zero when off
@property (nonatomic, readonly, getter=isActive) BOOL active;

/// Turns HiDPI on at a logical size. The result arrives later (usually within a second) on the main thread.
- (void)enableWithLogicalSize:(CGSize)size completion:(void (^)(BOOL ok, NSString *error))completion;
/// Turns HiDPI off and puts the display back as it was.
- (void)disable;
/// Called after the display is plugged back in or the Mac wakes: reattaches the mirror if it was lost.
- (void)repairIfNeeded;

@end
