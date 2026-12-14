#import "SettingsWindowController.h"
#import "SettingsKit.h"
#import "AppLanguage.h"
#import "Localization.h"
#import <ServiceManagement/ServiceManagement.h>

extern NSString * const CrisplineCheckForUpdatesKey;

@interface SettingsWindowController () <NSWindowDelegate>
@end

@implementation SettingsWindowController {
    NSSwitch *_launchAtLogin;
    NSSwitch *_checkUpdates;
}

+ (instancetype)sharedController {
    static SettingsWindowController *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[SettingsWindowController alloc] init]; });
    return instance;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 540, 500)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
    window.title = L(@"Crispline Settings");
    window.titlebarAppearsTransparent = YES;
    window.titleVisibility = NSWindowTitleHidden;
    window.movableByWindowBackground = YES;
    window.releasedWhenClosed = NO;
    self = [super initWithWindow:window];
    if (self) {
        window.delegate = self;
        [self buildUI];
    }
    return self;
}

- (void)buildUI {
    NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    _launchAtLogin = [SettingsKit switchWithTarget:self action:@selector(toggleLogin:)];
    _checkUpdates = [SettingsKit switchWithTarget:self action:@selector(toggleUpdates:)];
    NSButton *checkNow = [NSButton buttonWithTitle:L(@"Check Now") target:self action:@selector(checkNow:)];

    NSArray<NSView *> *views = @[
        [SettingsKit headerWithTitle:@"Crispline" subtitle:L(@"Sharp HiDPI text on external displays")],

        [SettingsKit sectionTitle:L(@"General") symbol:@"gearshape.fill" color:[NSColor systemGrayColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Language") subtitle:nil control:[AppLanguage popUpButton]],
            [SettingsKit rowWithTitle:L(@"Launch at login") subtitle:nil control:_launchAtLogin],
            [SettingsKit rowWithTitle:L(@"Check for updates automatically") subtitle:nil control:_checkUpdates],
            [SettingsKit rowWithTitle:[NSString stringWithFormat:L(@"Version %@"), version] subtitle:nil control:checkNow],
        ]],

        [SettingsKit sectionTitle:L(@"How to Use") symbol:@"display" color:[NSColor systemBlueColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Click the display icon in the menu bar and pick a size for each external display.")
                             subtitle:L(@"A smaller size makes text bigger. Text size 150% looks like a typical Retina setting.")
                              control:nil],
            [SettingsKit rowWithTitle:L(@"If the screen goes black, just wait.")
                             subtitle:L(@"Crispline goes back to the previous setting after 15 seconds unless you click Keep.")
                              control:nil],
            [SettingsKit rowWithTitle:L(@"Your choice is remembered for each display.")
                             subtitle:L(@"It is turned back on when you plug the display in or wake your Mac. Quitting Crispline turns HiDPI off.")
                              control:nil],
        ]],
    ];
    [SettingsKit installForm:[SettingsKit formWithViews:views width:540] inWindow:self.window];
}

- (void)refresh {
    _launchAtLogin.state = [SMAppService mainAppService].status == SMAppServiceStatusEnabled;
    _checkUpdates.state = [[NSUserDefaults standardUserDefaults] boolForKey:CrisplineCheckForUpdatesKey];
}

- (void)showWindow:(id)sender {
    [self refresh];
    if (!self.window.isVisible) [self.window center];
    [NSApp activateIgnoringOtherApps:YES];
    [super showWindow:sender];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)windowDidBecomeKey:(NSNotification *)notification { [self refresh]; }

- (void)toggleLogin:(NSSwitch *)sender {
    SMAppService *svc = [SMAppService mainAppService];
    NSError *err = nil;
    if (sender.state == NSControlStateValueOn) [svc registerAndReturnError:&err];
    else [svc unregisterAndReturnError:&err];
    if (err) NSBeep();
    [self refresh];
}

- (void)toggleUpdates:(NSSwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.state == NSControlStateValueOn forKey:CrisplineCheckForUpdatesKey];
}

- (void)checkNow:(id)sender { if (self.onCheckForUpdates) self.onCheckForUpdates(); }

@end
