#import "AppDelegate.h"
#import "HiDPIManager.h"
#import "Localization.h"
#import "SettingsWindowController.h"
#import "UpdateChecker.h"
#import "DisplayBrightness.h"
#import "BrightnessUI.h"
#import "HotkeyManager.h"
#import <Carbon/Carbon.h>
#import <ServiceManagement/ServiceManagement.h>
#import <os/log.h>

#define TDLog(fmt, ...) os_log(OS_LOG_DEFAULT, "%{public}s", [[NSString stringWithFormat:(fmt), ##__VA_ARGS__] UTF8String])

// Saved per display: { "vendor-model-serial": "1680x1120" }
static NSString * const kSavedSizesKey = @"CrisplineSavedSizes";
static NSString * const kDidSetupLoginKey = @"CrisplineDidSetupLoginItem";
NSString * const CrisplineCheckForUpdatesKey = @"CrisplineCheckForUpdatesAutomatically";
NSString * const CrisplineBrightnessShortcutsKey = @"CrisplineBrightnessShortcuts";
NSString * const CrisplinePrefsDidChangeNotification = @"CrisplinePrefsDidChange";
static const NSInteger kBrightnessStep = 10;
static const NSTimeInterval kConfirmSeconds = 15;

@interface AppDelegate () <NSMenuDelegate> {
    NSStatusItem *_statusItem;
    NSMenu *_menu;
    NSMutableDictionary<NSString *, HiDPIManager *> *_managers; // display key -> manager
    BOOL _reconfigScheduled;
    BOOL _confirming; // while asking "Keep this resolution?", don't sync automatically
    UpdateChecker *_updateChecker;
}
@end

static void DisplayReconfigured(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *ctx) {
    if (flags & kCGDisplayBeginConfigurationFlag) return;
    AppDelegate *self_ = (__bridge AppDelegate *)ctx;
    dispatch_async(dispatch_get_main_queue(), ^{ [self_ performSelector:@selector(scheduleSync)]; });
}

@implementation AppDelegate

#pragma mark - Lifecycle

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    pid_t myPid = getpid();
    for (NSRunningApplication *other in [NSRunningApplication runningApplicationsWithBundleIdentifier:[NSBundle mainBundle].bundleIdentifier]) {
        if (other.processIdentifier != myPid && !other.isTerminated) { [NSApp terminate:nil]; return; }
    }

    [[NSUserDefaults standardUserDefaults] registerDefaults:@{CrisplineCheckForUpdatesKey: @YES, CrisplineBrightnessShortcutsKey: @YES}];
    _managers = [NSMutableDictionary dictionary];

    _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    _statusItem.autosaveName = @"crispline";
    NSImage *img = [NSImage imageWithSystemSymbolName:@"display" accessibilityDescription:@"Crispline"];
    img.template = YES;
    _statusItem.button.image = img;
    _statusItem.button.toolTip = L(@"Crispline: sharp HiDPI text on external displays");
    _menu = [[NSMenu alloc] init];
    _menu.delegate = self;
    _statusItem.menu = _menu;

    CGDisplayRegisterReconfigurationCallback(DisplayReconfigured, (__bridge void *)self);
    [[NSWorkspace sharedWorkspace].notificationCenter addObserver:self selector:@selector(scheduleSync)
                                                             name:NSWorkspaceDidWakeNotification object:nil];
    [[NSWorkspace sharedWorkspace].notificationCenter addObserver:self selector:@selector(scheduleSync)
                                                             name:NSWorkspaceScreensDidWakeNotification object:nil];

    [self setupLoginItemOnFirstRun];
    [[DisplayBrightness shared] reapplySoftwareDimming];
    [self syncDisplays];
    [self registerShortcuts];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(registerShortcuts)
                                                 name:CrisplinePrefsDidChangeNotification object:nil];

    _updateChecker = [[UpdateChecker alloc] initWithRepository:@"tikacrazy/crispline" defaultsPrefix:@"Crispline"];
    __weak AppDelegate *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        AppDelegate *s = weakSelf;
        if (s && [[NSUserDefaults standardUserDefaults] boolForKey:CrisplineCheckForUpdatesKey]) [s->_updateChecker checkInBackgroundIfDue];
    });
}

- (void)applicationWillTerminate:(NSNotification *)note {
    CGDisplayRemoveReconfigurationCallback(DisplayReconfigured, (__bridge void *)self);
    for (HiDPIManager *m in _managers.allValues) [m disable];
    [_managers removeAllObjects];
    [[DisplayBrightness shared] restoreAllSoftwareDimming];
}

#pragma mark - Keeping displays in sync

- (void)scheduleSync {
    if (_reconfigScheduled) return;
    _reconfigScheduled = YES;
    // Wait until the system has finished reconfiguring, so plugging in or waking up doesn't flicker
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_reconfigScheduled = NO;
        if (self->_confirming) { [self scheduleSync]; return; }
        [self syncDisplays];
    });
}

- (void)syncDisplays {
    // macOS resets color tables when displays change, so software dimming is applied again.
    [[DisplayBrightness shared] refreshDisplays];
    [[DisplayBrightness shared] reapplySoftwareDimming];

    NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kSavedSizesKey] ?: @{};
    NSMutableDictionary<NSString *, NSNumber *> *online = [NSMutableDictionary dictionary];
    for (NSNumber *d in [HiDPIManager physicalDisplays]) online[[HiDPIManager keyForDisplay:d.unsignedIntValue]] = d;

    // Unplugged displays: remove the virtual display right away so windows don't get stuck on an invisible screen
    for (NSString *key in _managers.allKeys) {
        HiDPIManager *m = _managers[key];
        if (!online[key] || online[key].unsignedIntValue != m.physicalID) {
            TDLog(@"Display %@ is gone, turning HiDPI off", key);
            [m disable];
            [_managers removeObjectForKey:key];
        }
    }

    // Connected displays with a saved setting: turn HiDPI back on or repair the mirror
    for (NSString *key in online) {
        NSString *sizeStr = saved[key];
        if (!sizeStr) continue;
        NSSize size = NSSizeFromString([NSString stringWithFormat:@"{%@}", [sizeStr stringByReplacingOccurrencesOfString:@"x" withString:@","]]);
        HiDPIManager *m = _managers[key];
        if (m.isActive && NSEqualSizes(m.activeSize, size)) { [m repairIfNeeded]; continue; }
        [m disable];
        m = [[HiDPIManager alloc] initWithPhysicalDisplay:online[key].unsignedIntValue];
        _managers[key] = m;
        [m enableWithLogicalSize:size completion:^(BOOL ok, NSString *err) {
            if (ok) return;
            TDLog(@"Couldn't turn HiDPI back on for %@: %@", key, err);
            if (self->_managers[key] == m) [self->_managers removeObjectForKey:key];
        }];
    }
}

#pragma mark - Menu

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    NSArray<NSNumber *> *displays = [HiDPIManager physicalDisplays];
    if (displays.count == 0) {
        [menu addItem:[self disabledItem:L(@"No external display connected")]];
        [menu addItem:[NSMenuItem separatorItem]];
    }
    for (NSNumber *dn in displays) {
        CGDirectDisplayID d = dn.unsignedIntValue;
        NSString *key = [HiDPIManager keyForDisplay:d];
        HiDPIManager *m = _managers[key];

        NSMenuItem *header = [self disabledItem:[HiDPIManager nameOfDisplay:d]];
        header.attributedTitle = [[NSAttributedString alloc] initWithString:header.title
                                                                 attributes:@{NSFontAttributeName: [NSFont boldSystemFontOfSize:13]}];
        [menu addItem:header];
        [self addBrightnessItemsForDisplay:d toMenu:menu];
        [menu addItem:[self captionItem:L(@"Sharp text (HiDPI)")]];

        NSMenuItem *off = [[NSMenuItem alloc] initWithTitle:L(@"Off (macOS default)") action:@selector(onTurnOff:) keyEquivalent:@""];
        off.target = self;
        off.representedObject = key;
        off.state = m.isActive ? NSControlStateValueOff : NSControlStateValueOn;
        [menu addItem:off];

        CGSize native = [HiDPIManager nativePixelSizeOfDisplay:d];
        for (NSValue *v in [HiDPIManager candidateSizesForDisplay:d]) {
            NSSize s = v.sizeValue;
            NSString *title = [NSString stringWithFormat:L(@"%d × %d HiDPI   (text size %d%%)"),
                               (int)s.width, (int)s.height, (int)lround(native.width / s.width * 100)];
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(onChooseSize:) keyEquivalent:@""];
            item.target = self;
            item.representedObject = @{@"key": key, @"display": dn, @"size": v};
            item.state = (m.isActive && NSEqualSizes(m.activeSize, s)) ? NSControlStateValueOn : NSControlStateValueOff;
            [menu addItem:item];
        }
        [menu addItem:[NSMenuItem separatorItem]];
    }

    NSMenuItem *login = [[NSMenuItem alloc] initWithTitle:L(@"Launch at Login") action:@selector(onToggleLogin:) keyEquivalent:@""];
    login.target = self;
    login.state = [SMAppService mainAppService].status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:login];
    NSMenuItem *settings = [[NSMenuItem alloc] initWithTitle:L(@"Settings…") action:@selector(onSettings:) keyEquivalent:@","];
    settings.target = self;
    [menu addItem:settings];
    NSMenuItem *updates = [[NSMenuItem alloc] initWithTitle:L(@"Check for Updates…") action:@selector(onCheckForUpdates:) keyEquivalent:@""];
    updates.target = self;
    [menu addItem:updates];
    NSMenuItem *about = [[NSMenuItem alloc] initWithTitle:L(@"About Crispline") action:@selector(onAbout:) keyEquivalent:@""];
    about.target = self;
    [menu addItem:about];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:[[NSMenuItem alloc] initWithTitle:L(@"Quit Crispline") action:@selector(terminate:) keyEquivalent:@"q"]];
}

- (NSMenuItem *)captionItem:(NSString *)title {
    NSMenuItem *i = [self disabledItem:title];
    i.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:11 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: [NSColor secondaryLabelColor],
    }];
    return i;
}

/// Brightness (and contrast, when the display supports it) sliders. Values are read in the background.
- (void)addBrightnessItemsForDisplay:(CGDirectDisplayID)d toMenu:(NSMenu *)menu {
    DisplayBrightness *db = [DisplayBrightness shared];
    BrightnessSliderView *brightness = [[BrightnessSliderView alloc] initWithSymbol:@"sun.max" title:L(@"Brightness") onChange:^(NSInteger v) {
        [db setBrightness:v forDisplay:d];
    }];
    BrightnessSliderView *contrast = [[BrightnessSliderView alloc] initWithSymbol:@"circle.lefthalf.filled" title:L(@"Contrast") onChange:^(NSInteger v) {
        [db setContrast:v forDisplay:d];
    }];
    NSMenuItem *bItem = [[NSMenuItem alloc] init];
    bItem.view = brightness;
    NSMenuItem *cItem = [[NSMenuItem alloc] init];
    cItem.view = contrast;
    NSMenuItem *note = [self captionItem:L(@"Dimmed in software: this display doesn't accept brightness commands")];
    note.hidden = YES;

    void (^update)(void) = ^{
        brightness.value = [db brightnessForDisplay:d];
        NSInteger c = [db contrastForDisplay:d];
        contrast.value = c;
        cItem.hidden = c < 0;
        note.hidden = [db methodForDisplay:d] != BrightnessMethodSoftware;
    };
    update();
    cItem.hidden = YES;
    [menu addItem:bItem];
    [menu addItem:cItem];
    [menu addItem:note];
    [db loadDisplay:d completion:update];
}

#pragma mark - Brightness shortcuts

- (void)registerShortcuts {
    HotkeyManager *hk = [HotkeyManager shared];
    [hk unregisterAll];
    if (![[NSUserDefaults standardUserDefaults] boolForKey:CrisplineBrightnessShortcutsKey]) return;
    NSEventModifierFlags mods = NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand;
    __weak AppDelegate *weakSelf = self;
    [hk registerKeyCode:kVK_UpArrow modifiers:mods handler:^{ [weakSelf stepBrightness:+kBrightnessStep]; }];
    [hk registerKeyCode:kVK_DownArrow modifiers:mods handler:^{ [weakSelf stepBrightness:-kBrightnessStep]; }];
}

/// The external display under the pointer (the real one, also when HiDPI shows a virtual display there).
- (CGDirectDisplayID)displayUnderPointer:(NSScreen **)outScreen {
    NSPoint p = [NSEvent mouseLocation];
    for (NSScreen *screen in NSScreen.screens) {
        if (!NSMouseInRect(p, screen.frame, NO)) continue;
        CGDirectDisplayID d = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
        if (outScreen) *outScreen = screen;
        for (HiDPIManager *m in _managers.allValues) {
            if (m.virtualID == d) return m.physicalID;
        }
        return d;
    }
    return kCGNullDirectDisplay;
}

- (void)stepBrightness:(NSInteger)delta {
    NSScreen *screen = nil;
    CGDirectDisplayID d = [self displayUnderPointer:&screen];
    if (d == kCGNullDirectDisplay || CGDisplayIsBuiltin(d)) { NSBeep(); return; }
    DisplayBrightness *db = [DisplayBrightness shared];
    void (^apply)(void) = ^{
        NSInteger current = [db brightnessForDisplay:d];
        if (current < 0) current = 50;
        NSInteger next = MAX(0, MIN(100, (current + delta) / kBrightnessStep * kBrightnessStep));
        if (next == current) next = MAX(0, MIN(100, current + delta));
        [db setBrightness:next forDisplay:d];
        [BrightnessHUD showLevel:next software:[db methodForDisplay:d] == BrightnessMethodSoftware onScreen:screen];
    };
    if ([db methodForDisplay:d] == BrightnessMethodUnknown) [db loadDisplay:d completion:apply];
    else apply();
}

- (NSMenuItem *)disabledItem:(NSString *)title {
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    i.enabled = NO;
    return i;
}

#pragma mark - Actions

- (void)saveSize:(NSString *)sizeStr forKey:(NSString *)key {
    NSMutableDictionary *saved = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:kSavedSizesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (sizeStr) saved[key] = sizeStr; else [saved removeObjectForKey:key];
    [[NSUserDefaults standardUserDefaults] setObject:saved forKey:kSavedSizesKey];
}

- (void)onTurnOff:(NSMenuItem *)sender {
    NSString *key = sender.representedObject;
    [_managers[key] disable];
    [_managers removeObjectForKey:key];
    [self saveSize:nil forKey:key];
}

- (void)onChooseSize:(NSMenuItem *)sender {
    NSDictionary *info = sender.representedObject;
    NSString *key = info[@"key"];
    CGDirectDisplayID d = [info[@"display"] unsignedIntValue];
    NSSize size = [info[@"size"] sizeValue];
    NSString *previous = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kSavedSizesKey][key];

    HiDPIManager *m = _managers[key];
    if (!m || m.physicalID != d) { [m disable]; m = [[HiDPIManager alloc] initWithPhysicalDisplay:d]; _managers[key] = m; }
    _confirming = YES; // no automatic sync until the user picks Keep or Revert
    [m enableWithLogicalSize:size completion:^(BOOL ok, NSString *err) {
        if (!ok) {
            self->_confirming = NO;
            [self->_managers removeObjectForKey:key];
            NSAlert *a = [[NSAlert alloc] init];
            a.messageText = L(@"Couldn't turn on HiDPI");
            a.informativeText = err ?: L(@"Unknown error.");
            [NSApp activateIgnoringOtherApps:YES];
            [a runModal];
            [self saveSize:previous forKey:key];
            [self syncDisplays];
            return;
        }
        // Ask like macOS does: unless Keep is clicked within 15 seconds, go back (in case the screen went black)
        BOOL keep = [self confirmKeep];
        self->_confirming = NO;
        if (keep) {
            [self saveSize:[NSString stringWithFormat:@"%.0fx%.0f", size.width, size.height] forKey:key];
        } else {
            [m disable];
            [self->_managers removeObjectForKey:key];
            [self saveSize:previous forKey:key];
            [self syncDisplays];
        }
    }];
}

- (BOOL)confirmKeep {
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = L(@"Keep this resolution?");
    a.informativeText = [NSString stringWithFormat:L(@"Going back in %d seconds unless you click Keep."), (int)kConfirmSeconds];
    [a addButtonWithTitle:L(@"Keep")];
    [a addButtonWithTitle:L(@"Revert")];
    __block int left = (int)kConfirmSeconds;
    NSTimer *t = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        left--;
        a.informativeText = [NSString stringWithFormat:L(@"Going back in %d seconds unless you click Keep."), left];
        if (left <= 0) { [timer invalidate]; [NSApp abortModal]; }
    }];
    [[NSRunLoop mainRunLoop] addTimer:t forMode:NSModalPanelRunLoopMode];
    [NSApp activateIgnoringOtherApps:YES];
    NSModalResponse r = [a runModal];
    [t invalidate];
    return r == NSAlertFirstButtonReturn;
}

- (void)onSettings:(id)sender {
    SettingsWindowController *c = [SettingsWindowController sharedController];
    __weak AppDelegate *weakSelf = self;
    c.onCheckForUpdates = ^{ [weakSelf onCheckForUpdates:nil]; };
    [c showWindow:nil];
}

- (void)onCheckForUpdates:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    [_updateChecker checkNow];
}

- (void)onAbout:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    NSString *text = L(@"Sharp HiDPI text on external displays.\nFree and open source (MIT).\ngithub.com/tikacrazy/crispline");
    NSAttributedString *credits = [[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:11],
        NSForegroundColorAttributeName: [NSColor secondaryLabelColor],
    }];
    [NSApp orderFrontStandardAboutPanelWithOptions:@{NSAboutPanelOptionCredits: credits}];
}

#pragma mark - Launch at login

- (void)setupLoginItemOnFirstRun {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud boolForKey:kDidSetupLoginKey]) return;
    NSError *e = nil;
    if ([[SMAppService mainAppService] registerAndReturnError:&e]) [ud setBool:YES forKey:kDidSetupLoginKey];
    else TDLog(@"Registering the login item failed: %@", e);
}

- (void)onToggleLogin:(NSMenuItem *)sender {
    SMAppService *svc = [SMAppService mainAppService];
    NSError *e = nil;
    if (svc.status == SMAppServiceStatusEnabled) [svc unregisterAndReturnError:&e];
    else [svc registerAndReturnError:&e];
    if (e) TDLog(@"Changing the login item failed: %@", e);
}

@end
