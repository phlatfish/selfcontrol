//
//  SCMenuBarController.m
//  SelfControl
//

#import "SCMenuBarController.h"
#import "SCDailyLimitManager.h"
#import "SCDailyLimitGroup.h"
#import "SCSettings.h"
#import "SCUIUtilities.h"
#import "SCLoginItemManager.h"
#import "SCBypassManager.h"

@interface SCMenuBarController () {
    NSStatusItem* statusItem;
    NSTimer* refreshTimer;
    NSMenu* menu;
}
@end

@implementation SCMenuBarController

- (instancetype)init {
    if (self = [super init]) {
        statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength: NSVariableStatusItemLength];
        statusItem.button.font = [NSFont menuFontOfSize: 12];

        menu = [[NSMenu alloc] init];
        statusItem.menu = menu;

        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(refreshStatusItem)
                                                     name: SCDailyLimitUsageDidChangeNotification
                                                   object: nil];
        // the daemon posts this one via the distributed center
        [[NSDistributedNotificationCenter defaultCenter] addObserver: self
                                                           selector: @selector(refreshStatusItem)
                                                               name: @"SCConfigurationChangedNotification"
                                                             object: nil];

        refreshTimer = [NSTimer scheduledTimerWithTimeInterval: 30.0
                                                      repeats: YES
                                                        block:^(NSTimer * _Nonnull timer) {
            [self refreshStatusItem];
        }];

        [self refreshStatusItem];
    }
    return self;
}

- (void)dealloc {
    [refreshTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [[NSStatusBar systemStatusBar] removeStatusItem: statusItem];
}

+ (NSString*)formatSeconds:(NSTimeInterval)seconds {
    int totalMinutes = (int)floor(seconds / 60.0);
    if (totalMinutes >= 60) {
        return [NSString stringWithFormat: @"%dh %dm", totalMinutes / 60, totalMinutes % 60];
    } else if (totalMinutes > 0) {
        return [NSString stringWithFormat: @"%dm", totalMinutes];
    } else {
        return @"<1m";
    }
}

- (void)refreshStatusItem {
    // ---- compute title ----
    NSString* title = @"SC";

    if ([SCUIUtilities blockIsRunning]) {
        NSDate* endDate = [[SCSettings sharedSettings] valueForKey: @"BlockEndDate"];
        NSTimeInterval remaining = [endDate timeIntervalSinceNow];
        if (remaining > 0) {
            title = [NSString stringWithFormat: @"Blocked %@", [SCMenuBarController formatSeconds: remaining]];
        } else {
            title = @"Blocked";
        }
    } else {
        // find the group with the least remaining time
        NSTimeInterval minRemaining = NSTimeIntervalSince1970;
        BOOL anyGroups = NO;
        for (SCDailyLimitGroup* group in [[SCDailyLimitManager sharedManager] groups]) {
            if (!group.enabled || group.dailyMinutes <= 0) continue;
            anyGroups = YES;
            NSTimeInterval remaining = [[SCDailyLimitManager sharedManager] remainingSecondsForGroup: group];
            if (minRemaining == NSTimeIntervalSince1970 || remaining < minRemaining) {
                minRemaining = remaining;
            }
        }
        if (anyGroups) {
            title = [NSString stringWithFormat: @"%@ left", [SCMenuBarController formatSeconds: minRemaining]];
        }
    }

    statusItem.button.title = title;

    // ---- rebuild menu ----
    [menu removeAllItems];

    NSArray<SCDailyLimitGroup*>* groups = [[SCDailyLimitManager sharedManager] groups];
    if (groups.count > 0) {
        NSMenuItem* header = [[NSMenuItem alloc] initWithTitle: @"Daily Website Limits" action: nil keyEquivalent: @""];
        header.enabled = NO;
        [menu addItem: header];

        for (SCDailyLimitGroup* group in groups) {
            NSString* detail;
            if (!group.enabled) {
                detail = @"disabled";
            } else if (group.dailyMinutes <= 0) {
                detail = @"no limit";
            } else {
                NSTimeInterval remaining = [[SCDailyLimitManager sharedManager] remainingSecondsForGroup: group];
                detail = [NSString stringWithFormat: @"%@ left today", [SCMenuBarController formatSeconds: remaining]];
                if (remaining <= 0) detail = @"limit reached";
            }
            NSMenuItem* item = [[NSMenuItem alloc] initWithTitle: [NSString stringWithFormat: @"%@ — %@", group.name, detail]
                                                         action: nil
                                                  keyEquivalent: @""];
            item.enabled = NO;
            [menu addItem: item];
        }
        [menu addItem: [NSMenuItem separatorItem]];
    }

    if ([SCUIUtilities blockIsRunning]) {
        NSDate* endDate = [[SCSettings sharedSettings] valueForKey: @"BlockEndDate"];
        NSString* endString = endDate != nil ? [NSDateFormatter localizedStringFromDate: endDate
                                                                            dateStyle: NSDateFormatterNoStyle
                                                                            timeStyle: NSDateFormatterShortStyle] : @"?";
        NSMenuItem* blockedItem = [[NSMenuItem alloc] initWithTitle: [NSString stringWithFormat: @"Blocked until %@", endString]
                                                            action: nil
                                                     keyEquivalent: @""];
        blockedItem.enabled = NO;
        [menu addItem: blockedItem];
        [menu addItem: [NSMenuItem separatorItem]];
    }

    NSMenuItem* openItem = [[NSMenuItem alloc] initWithTitle: @"Open SelfControl"
                                                     action: @selector(showMainWindow:)
                                              keyEquivalent: @"o"];
    openItem.target = self;
    [menu addItem: openItem];

    NSMenuItem* limitsItem = [[NSMenuItem alloc] initWithTitle: @"Daily Limits…"
                                                       action: @selector(showDailyLimits:)
                                                keyEquivalent: @"l"];
    limitsItem.target = self;
    [menu addItem: limitsItem];

    NSMenuItem* bypassItem = [[NSMenuItem alloc] initWithTitle: @"Emergency Bypass…"
                                                      action: @selector(showBypass:)
                                               keyEquivalent: @"b"];
    bypassItem.target = self;
    [menu addItem: bypassItem];

    [menu addItem: [NSMenuItem separatorItem]];

    NSMenuItem* loginItem = [[NSMenuItem alloc] initWithTitle: @"Launch at Login"
                                                      action: @selector(toggleLaunchAtLogin:)
                                               keyEquivalent: @""];
    loginItem.target = self;
    loginItem.state = [[SCLoginItemManager sharedManager] launchAtLoginEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem: loginItem];

    [menu addItem: [NSMenuItem separatorItem]];

    NSMenuItem* quitItem = [[NSMenuItem alloc] initWithTitle: @"Quit SelfControl"
                                                     action: @selector(quitApp:)
                                              keyEquivalent: @"q"];
    quitItem.target = self;
    [menu addItem: quitItem];
}

- (void)showMainWindow:(id)sender {
    if ([self.delegate respondsToSelector: @selector(menuBarShowMainWindow:)]) {
        [self.delegate menuBarShowMainWindow: sender];
    }
}
- (void)showDailyLimits:(id)sender {
    if ([self.delegate respondsToSelector: @selector(menuBarShowDailyLimitsWindow:)]) {
        [self.delegate menuBarShowDailyLimitsWindow: sender];
    }
}
- (void)showBypass:(id)sender {
    if ([self.delegate respondsToSelector: @selector(menuBarShowBypassWindow:)]) {
        [self.delegate menuBarShowBypassWindow: sender];
    }
}
- (void)toggleLaunchAtLogin:(id)sender {
    SCLoginItemManager* manager = [SCLoginItemManager sharedManager];
    [manager setLaunchAtLoginEnabled: ![manager launchAtLoginEnabled]];
    [self refreshStatusItem];
}
- (void)quitApp:(id)sender {
    [NSApp terminate: nil];
}

@end
