#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BrightnessMethod) {
    BrightnessMethodUnknown,   // not checked yet
    BrightnessMethodHardware,  // the display's own backlight, over DDC/CI
    BrightnessMethodSoftware,  // dimming by scaling the display's colors (gamma)
};

/// Brightness and contrast for external displays.
///
/// Displays that support DDC/CI get their real backlight and contrast changed, like the buttons
/// on the display would. Others are dimmed in software, which can only make them darker than
/// the display's own setting. Values are 0–100.
@interface DisplayBrightness : NSObject

+ (instancetype)shared;

/// Re-reads which displays are connected. Call after displays change.
- (void)refreshDisplays;

/// How brightness is changed for the display. Unknown until the display has been checked.
- (BrightnessMethod)methodForDisplay:(CGDirectDisplayID)display;

/// Last known values; -1 when unknown.
- (NSInteger)brightnessForDisplay:(CGDirectDisplayID)display;
- (NSInteger)contrastForDisplay:(CGDirectDisplayID)display;

/// Checks the display (DDC or software) and reads its current values in the background.
/// The completion runs on the main thread.
- (void)loadDisplay:(CGDirectDisplayID)display completion:(void (^)(void))completion;

/// Sets a value. Fast repeated calls (from a slider) are merged so the display isn't flooded.
- (void)setBrightness:(NSInteger)value forDisplay:(CGDirectDisplayID)display;
- (void)setContrast:(NSInteger)value forDisplay:(CGDirectDisplayID)display;

/// Applies the saved software dimming again (macOS resets it when displays change).
- (void)reapplySoftwareDimming;
/// Removes software dimming from every display (on quit).
- (void)restoreAllSoftwareDimming;

@end

NS_ASSUME_NONNULL_END
