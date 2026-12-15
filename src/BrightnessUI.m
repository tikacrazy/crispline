#import "BrightnessUI.h"
#import "Localization.h"

@implementation BrightnessSliderView {
    NSSlider *_slider;
    NSTextField *_valueLabel;
    void (^_onChange)(NSInteger);
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title onChange:(void (^)(NSInteger))onChange {
    if ((self = [super initWithFrame:NSMakeRect(0, 0, 300, 30)])) {
        _onChange = [onChange copy];

        NSImage *img = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title];
        NSImageView *icon = [NSImageView imageViewWithImage:img ?: [NSImage new]];
        icon.contentTintColor = [NSColor secondaryLabelColor];
        icon.toolTip = title;

        _slider = [NSSlider sliderWithValue:50 minValue:0 maxValue:100 target:self action:@selector(sliderMoved:)];
        _slider.continuous = YES;
        _slider.controlSize = NSControlSizeSmall;
        _slider.toolTip = title;
        [_slider setAccessibilityLabel:title];

        _valueLabel = [NSTextField labelWithString:@""];
        _valueLabel.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
        _valueLabel.textColor = [NSColor secondaryLabelColor];
        _valueLabel.alignment = NSTextAlignmentRight;

        for (NSView *v in @[icon, _slider, _valueLabel]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [self addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [icon.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:22],
            [icon.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:16],
            [_slider.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:8],
            [_slider.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_valueLabel.leadingAnchor constraintEqualToAnchor:_slider.trailingAnchor constant:8],
            [_valueLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
            [_valueLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_valueLabel.widthAnchor constraintEqualToConstant:34],
        ]];
        self.value = -1;
    }
    return self;
}

- (void)setValue:(NSInteger)value {
    _value = value;
    _slider.enabled = value >= 0;
    _slider.integerValue = value >= 0 ? value : 0;
    _valueLabel.stringValue = value >= 0 ? [NSString stringWithFormat:@"%ld%%", (long)value] : @"…";
}

- (void)sliderMoved:(NSSlider *)sender {
    _value = sender.integerValue;
    _valueLabel.stringValue = [NSString stringWithFormat:@"%ld%%", (long)_value];
    if (_onChange) _onChange(_value);
}

@end

#pragma mark - HUD

@implementation BrightnessHUD

static NSPanel *sPanel;
static NSLevelIndicator *sBar;
static NSImageView *sIcon;
static NSTextField *sNote;
static NSTimer *sHideTimer;

+ (void)buildPanel {
    sPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200)
                                        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered defer:YES];
    sPanel.level = NSStatusWindowLevel;
    sPanel.opaque = NO;
    sPanel.backgroundColor = [NSColor clearColor];
    sPanel.ignoresMouseEvents = YES;
    sPanel.hasShadow = YES;
    sPanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary |
                                NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorFullScreenAuxiliary;

    NSVisualEffectView *bg = [[NSVisualEffectView alloc] initWithFrame:sPanel.contentView.bounds];
    bg.material = NSVisualEffectMaterialHUDWindow;
    bg.state = NSVisualEffectStateActive;
    bg.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    bg.wantsLayer = YES;
    bg.layer.cornerRadius = 18;
    bg.layer.masksToBounds = YES;
    bg.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    sPanel.contentView = bg;

    NSImage *sun = [[NSImage imageWithSystemSymbolName:@"sun.max.fill" accessibilityDescription:nil]
                    imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:64 weight:NSFontWeightRegular]];
    sIcon = [NSImageView imageViewWithImage:sun ?: [NSImage new]];
    sIcon.contentTintColor = [NSColor labelColor];

    sBar = [[NSLevelIndicator alloc] init];
    sBar.levelIndicatorStyle = NSLevelIndicatorStyleContinuousCapacity;
    sBar.minValue = 0;
    sBar.maxValue = 100;
    sBar.fillColor = [NSColor labelColor];
    sBar.warningValue = -1;
    sBar.criticalValue = -1;

    sNote = [NSTextField labelWithString:L(@"Software dimming")];
    sNote.font = [NSFont systemFontOfSize:10];
    sNote.textColor = [NSColor secondaryLabelColor];
    sNote.alignment = NSTextAlignmentCenter;

    for (NSView *v in @[sIcon, sBar, sNote]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [bg addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [sIcon.centerXAnchor constraintEqualToAnchor:bg.centerXAnchor],
        [sIcon.centerYAnchor constraintEqualToAnchor:bg.centerYAnchor constant:-14],
        [sBar.leadingAnchor constraintEqualToAnchor:bg.leadingAnchor constant:24],
        [sBar.trailingAnchor constraintEqualToAnchor:bg.trailingAnchor constant:-24],
        [sBar.bottomAnchor constraintEqualToAnchor:bg.bottomAnchor constant:-30],
        [sBar.heightAnchor constraintEqualToConstant:8],
        [sNote.centerXAnchor constraintEqualToAnchor:bg.centerXAnchor],
        [sNote.bottomAnchor constraintEqualToAnchor:bg.bottomAnchor constant:-10],
    ]];
}

+ (void)showLevel:(NSInteger)level software:(BOOL)software onScreen:(NSScreen *)screen {
    if (!sPanel) [self buildPanel];
    sBar.doubleValue = level;
    sNote.hidden = !software;
    NSScreen *target = screen ?: NSScreen.mainScreen;
    NSRect f = target.frame;
    [sPanel setFrameOrigin:NSMakePoint(NSMidX(f) - 100, NSMinY(f) + f.size.height * 0.14)];
    sPanel.alphaValue = 1;
    [sPanel orderFrontRegardless];

    [sHideTimer invalidate];
    sHideTimer = [NSTimer scheduledTimerWithTimeInterval:1.2 repeats:NO block:^(NSTimer *t) {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.35;
            sPanel.animator.alphaValue = 0;
        } completionHandler:^{
            if (sPanel.alphaValue == 0) [sPanel orderOut:nil];
        }];
    }];
}

@end
