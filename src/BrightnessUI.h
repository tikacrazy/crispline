#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/// A slider row for a menu: small symbol, slider and value, for brightness or contrast.
@interface BrightnessSliderView : NSView

- (instancetype)initWithSymbol:(NSString *)symbol
                         title:(NSString *)title
                      onChange:(void (^)(NSInteger value))onChange;

/// -1 shows the slider as not ready yet.
@property (nonatomic) NSInteger value;

@end

/// A small on-screen panel showing the brightness level, like the one macOS shows for its own keys.
@interface BrightnessHUD : NSObject

+ (void)showLevel:(NSInteger)level software:(BOOL)software onScreen:(nullable NSScreen *)screen;

@end

NS_ASSUME_NONNULL_END
