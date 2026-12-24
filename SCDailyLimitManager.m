//
//  SCDailyLimitManager.m
//  SelfControl
//

#import "SCDailyLimitManager.h"
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>

NSString* const SCDailyLimitUsageDidChangeNotification = @"SCDailyLimitUsageDidChangeNotification";
NSString* const SCDailyLimitGroupExhaustedNotification = @"SCDailyLimitGroupExhaustedNotification";

static NSString* const kGroupsDefaultsKey = @"SCDailyLimitGroups";
static NSString* const kUsageDefaultsKey = @"SCDailyLimitUsageByDay";

static const NSTimeInterval TRACKING_INTERVAL_SECS = 2.0;
static const NSTimeInterval IDLE_THRESHOLD_SECS = 120.0; // "a couple of minutes" without input
static const NSTimeInterval MAX_COUNTED_INTERVAL_SECS = 15.0;
static const NSTimeInterval LOW_TIME_WARNING_SECS = 60.0;

@interface SCDailyLimitManager () {
    dispatch_queue_t trackingQueue;
    NSTimer* trackingTimer;
    NSMutableSet<NSString*>* warnedGroupIds;
    NSMutableSet<NSString*>* exhaustedGroupIds;
    NSString* lastDayKey;
    BOOL systemAsleep;
    BOOL screenLocked;
    NSDate* lastCountDate;
}
@end

@implementation SCDailyLimitManager

+ (instancetype)sharedManager {
    static SCDailyLimitManager* manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[SCDailyLimitManager alloc] init];
    });
    return manager;
}

- (instancetype)init {
    if (self = [super init]) {
        trackingQueue = dispatch_queue_create("org.eyebeam.SelfControl.dailyLimitTracker", DISPATCH_QUEUE_SERIAL);
        warnedGroupIds = [NSMutableSet set];
        exhaustedGroupIds = [NSMutableSet set];
        lastDayKey = nil;
        systemAsleep = NO;
        screenLocked = NO;

        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(systemWillSleep:)
                                                     name: NSWorkspaceWillSleepNotification
                                                   object: nil];
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(systemDidWake:)
                                                     name: NSWorkspaceDidWakeNotification
                                                   object: nil];
        [[NSDistributedNotificationCenter defaultCenter] addObserver: self
                                                           selector: @selector(screenLockStateChanged:)
                                                               name: @"com.apple.screenIsLocked"
                                                             object: nil];
        [[NSDistributedNotificationCenter defaultCenter] addObserver: self
                                                           selector: @selector(screenLockStateChanged:)
                                                               name: @"com.apple.screenIsUnlocked"
                                                             object: nil];
    }
    return self;
}

- (void)dealloc {
    [self stopTracking];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [[NSDistributedNotificationCenter defaultCenter] removeObserver: self];
}

#pragma mark - Tracking timer

- (void)startTracking {
    if (trackingTimer != nil) return;

    // the timer itself lives on the main run loop; all the work happens on our serial queue
    trackingTimer = [NSTimer scheduledTimerWithTimeInterval: TRACKING_INTERVAL_SECS
                                                   repeats: YES
                                                     block:^(NSTimer * _Nonnull timer) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self performTrackingTick];
        });
    }];

    dispatch_async(trackingQueue, ^{
        @autoreleasepool {
            [self trackingTick];
        }
    });
}

- (void)stopTracking {
    [trackingTimer invalidate];
    trackingTimer = nil;
}

// runs on a background queue and hops onto our serial queue
- (void)performTrackingTick {
    @autoreleasepool {
        dispatch_sync(trackingQueue, ^{
            [self trackingTick];
        });
    }
}

- (void)trackingTick {
    NSDate* now = [NSDate date];
    NSString* todayKey = [self todayKeyForDate: now];

    // how much wall-clock time has passed since our last tick; we only count
    // this interval if the user was active for (at least the end of) it
    NSTimeInterval elapsed = lastCountDate != nil ? [now timeIntervalSinceDate: lastCountDate] : TRACKING_INTERVAL_SECS;
    lastCountDate = now;

    // handle day rollover: reset per-day warning/exhaustion state
    if (lastDayKey == nil) {
        lastDayKey = todayKey;
    } else if (![lastDayKey isEqualToString: todayKey]) {
        lastDayKey = todayKey;
        [warnedGroupIds removeAllObjects];
        [exhaustedGroupIds removeAllObjects];
        [self pruneUsageData];
    }

    // cheap early-out: nothing configured, nothing to do
    NSArray<SCDailyLimitGroup*>* groups = [self groups];
    NSMutableArray<SCDailyLimitGroup*>* activeGroups = [NSMutableArray array];
    for (SCDailyLimitGroup* group in groups) {
        if (group.enabled && group.dailyMinutes > 0 && group.domains.count > 0) {
            [activeGroups addObject: group];
        }
    }
    if (activeGroups.count == 0) return;

    // idle / sleep / lock detection: don't count time when the user isn't really there
    NSTimeInterval idleSeconds = CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType);
    BOOL userIsIdle = (idleSeconds > IDLE_THRESHOLD_SECS) || systemAsleep || screenLocked;
    if (userIsIdle) return;

    // figure out what the user is actively looking at
    NSString* frontmostBundleID = [[NSWorkspace sharedWorkspace] frontmostApplication].bundleIdentifier;
    NSString* activeURL = [self activeTabURLForBundleID: frontmostBundleID];
    if (activeURL == nil) return;

    // count this tick toward every matching group that still has budget left
    BOOL usageChanged = NO;
    NSMutableDictionary* usageForToday = [self usageDictionaryForDay: todayKey];

    for (SCDailyLimitGroup* group in activeGroups) {
        if ([exhaustedGroupIds containsObject: group.groupId]) continue;
        if (![group groupMatchesURLString: activeURL]) continue;

        NSTimeInterval used = [usageForToday[group.groupId] doubleValue];
        NSTimeInterval budget = group.dailyMinutes * 60.0;
        if (used >= budget) continue;

        // only count a bounded interval so suspended timers can't over-count
        NSTimeInterval interval = MIN(MAX_COUNTED_INTERVAL_SECS, MAX(0, elapsed));
        used += interval;
        usageForToday[group.groupId] = @(used);
        usageChanged = YES;

        if (used >= budget) {
            [exhaustedGroupIds addObject: group.groupId];
            [self notifyGroupExhausted: group];
        } else {
            NSTimeInterval remaining = budget - used;
            if (remaining <= LOW_TIME_WARNING_SECS && ![warnedGroupIds containsObject: group.groupId]) {
                [warnedGroupIds addObject: group.groupId];
                [self notifyLowTimeWarningForGroup: group remainingSeconds: remaining];
            }
        }
    }

    if (usageChanged) {
        [self saveUsageForDay: todayKey dictionary: usageForToday];
        [self postUsageDidChangeNotification];
    }
}

#pragma mark - Frontmost browser URL detection

// AppleScript snippets for grabbing the active tab URL, keyed by bundle identifier.
// Returns nil for unsupported apps or whenever the URL can't be determined
// (e.g. automation permission denied, no windows open, etc).
- (NSString*)activeTabURLForBundleID:(NSString*)bundleID {
    if (bundleID == nil) return nil;

    NSString* scriptSource = nil;

    if ([bundleID isEqualToString: @"com.apple.Safari"]) {
        scriptSource = @"tell application \"Safari\" to get URL of front document";
    } else if ([bundleID isEqualToString: @"org.mozilla.firefox"] ||
               [bundleID isEqualToString: @"org.mozilla.firefoxdeveloperedition"]) {
        scriptSource = @"tell application id \"org.mozilla.firefox\" to get URL of active tab of front window";
    } else {
        // Chromium-based browsers all share the same AppleScript dictionary shape
        static NSSet<NSString*>* chromiumBundleIDs = nil;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            chromiumBundleIDs = [NSSet setWithArray: @[
                @"com.google.Chrome",
                @"com.google.Chrome.canary",
                @"com.microsoft.edgemac",
                @"com.brave.Browser",
                @"com.operasoftware.Opera",
                @"com.vivaldi.Vivaldi",
                @"company.thebrowser.Browser", // Arc
                @"com.chromium.Chromium",
                @"org.chromium.Chromium",
                @"com.yandex.desktop.yandex-browser"
            ]];
        });

        if ([chromiumBundleIDs containsObject: bundleID]) {
            scriptSource = [NSString stringWithFormat: @"tell application id \"%@\" to get URL of active tab of front window", bundleID];
        }
    }

    if (scriptSource == nil) return nil;

    NSDictionary* scriptError = nil;
    NSAppleScript* script = [[NSAppleScript alloc] initWithSource: scriptSource];
    NSAppleEventDescriptor* result = [script executeAndReturnError: &scriptError];

    if (result == nil || scriptError != nil) {
        // common, expected failures: automation not yet authorized, no window open, etc.
        // don't spam logs for these.
        return nil;
    }

    NSString* urlString = result.stringValue;
    if (urlString.length == 0) return nil;

    // ignore internal browser pages
    if ([urlString hasPrefix: @"chrome://"] ||
        [urlString hasPrefix: @"chrome-extension://"] ||
        [urlString hasPrefix: @"edge://"] ||
        [urlString hasPrefix: @"about:"] ||
        [urlString hasPrefix: @"brave://"] ||
        [urlString hasPrefix: @"opera:"] ||
        [urlString hasPrefix: @"vivaldi:"] ||
        [urlString hasPrefix: @"arc:"]) {
        return nil;
    }

    return urlString;
}

#pragma mark - Groups CRUD

- (NSArray<SCDailyLimitGroup*>*)groups {
    NSArray* dicts = [[NSUserDefaults standardUserDefaults] arrayForKey: kGroupsDefaultsKey];
    if (dicts == nil) return @[];

    NSMutableArray<SCDailyLimitGroup*>* groups = [NSMutableArray arrayWithCapacity: dicts.count];
    for (NSDictionary* dict in dicts) {
        SCDailyLimitGroup* group = [SCDailyLimitGroup groupFromDictionary: dict];
        if (group != nil) [groups addObject: group];
    }
    return groups;
}

- (void)saveGroups:(NSArray<SCDailyLimitGroup*>*)groups {
    NSMutableArray* dicts = [NSMutableArray arrayWithCapacity: groups.count];
    for (SCDailyLimitGroup* group in groups) {
        [dicts addObject: [group dictionaryRepresentation]];
    }
    [[NSUserDefaults standardUserDefaults] setObject: dicts forKey: kGroupsDefaultsKey];
    [self postUsageDidChangeNotification];
}

- (void)addGroup:(SCDailyLimitGroup*)group {
    NSMutableArray<SCDailyLimitGroup*>* groups = [[self groups] mutableCopy];
    [groups addObject: group];
    [self saveGroups: groups];
}

- (void)removeGroupWithID:(NSString*)groupId {
    NSMutableArray<SCDailyLimitGroup*>* groups = [[self groups] mutableCopy];
    NSMutableArray<SCDailyLimitGroup*>* kept = [NSMutableArray array];
    for (SCDailyLimitGroup* group in groups) {
        if (![group.groupId isEqualToString: groupId]) {
            [kept addObject: group];
        }
    }
    [self saveGroups: kept];
    [self resetStateForGroupID: groupId];
}

- (void)updateGroup:(SCDailyLimitGroup*)group {
    NSMutableArray<SCDailyLimitGroup*>* groups = [[self groups] mutableCopy];
    for (NSUInteger i = 0; i < groups.count; i++) {
        if ([groups[i].groupId isEqualToString: group.groupId]) {
            groups[i] = group;
            break;
        }
    }
    [self saveGroups: groups];
    [self resetStateForGroupID: group.groupId];
}

// clears the in-memory warned/exhausted flags for a group so edits take effect
// immediately rather than waiting for the next day
- (void)resetStateForGroupID:(NSString*)groupId {
    dispatch_async(trackingQueue, ^{
        [warnedGroupIds removeObject: groupId];
        [exhaustedGroupIds removeObject: groupId];
    });
}

- (nullable SCDailyLimitGroup*)groupWithID:(NSString*)groupId {
    for (SCDailyLimitGroup* group in [self groups]) {
        if ([group.groupId isEqualToString: groupId]) return group;
    }
    return nil;
}

#pragma mark - Usage tracking

+ (NSString*)dayKeyForDate:(NSDate*)date {
    static NSDateFormatter* formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"yyyy-MM-dd";
        formatter.locale = [NSLocale localeWithLocaleIdentifier: @"en_US_POSIX"];
    });
    return [formatter stringFromDate: date];
}

- (NSString*)todayKeyForDate:(NSDate*)date {
    return [SCDailyLimitManager dayKeyForDate: date];
}

// usage storage shape: { "yyyy-MM-dd": { groupId: seconds } }
- (NSMutableDictionary*)usageDictionaryForDay:(NSString*)dayKey {
    NSDictionary* allUsage = [[NSUserDefaults standardUserDefaults] dictionaryForKey: kUsageDefaultsKey];
    NSMutableDictionary* dayUsage = [allUsage[dayKey] mutableCopy];
    if (dayUsage == nil) dayUsage = [NSMutableDictionary dictionary];
    return dayUsage;
}

- (void)saveUsageForDay:(NSString*)dayKey dictionary:(NSDictionary*)dayUsage {
    NSMutableDictionary* allUsage = [[[NSUserDefaults standardUserDefaults] dictionaryForKey: kUsageDefaultsKey] mutableCopy];
    if (allUsage == nil) allUsage = [NSMutableDictionary dictionary];
    allUsage[dayKey] = dayUsage;
    [[NSUserDefaults standardUserDefaults] setObject: allUsage forKey: kUsageDefaultsKey];
}

- (void)pruneUsageData {
    // keep only today and yesterday so the defaults don't grow forever
    NSDate* now = [NSDate date];
    NSString* todayKey = [self todayKeyForDate: now];
    NSString* yesterdayKey = [self todayKeyForDate: [now dateByAddingTimeInterval: -86400]];

    NSDictionary* allUsage = [[NSUserDefaults standardUserDefaults] dictionaryForKey: kUsageDefaultsKey];
    NSMutableDictionary* pruned = [NSMutableDictionary dictionary];
    for (NSString* key in allUsage) {
        if ([key isEqualToString: todayKey] || [key isEqualToString: yesterdayKey]) {
            pruned[key] = allUsage[key];
        }
    }
    [[NSUserDefaults standardUserDefaults] setObject: pruned forKey: kUsageDefaultsKey];
}

- (NSTimeInterval)secondsUsedTodayForGroup:(SCDailyLimitGroup*)group {
    NSString* todayKey = [self todayKeyForDate: [NSDate date]];
    NSDictionary* dayUsage = [[NSUserDefaults standardUserDefaults] dictionaryForKey: kUsageDefaultsKey][todayKey];
    return [dayUsage[group.groupId] doubleValue];
}

- (NSTimeInterval)remainingSecondsForGroup:(SCDailyLimitGroup*)group {
    NSTimeInterval remaining = group.dailyMinutes * 60.0 - [self secondsUsedTodayForGroup: group];
    return MAX(0, remaining);
}

- (BOOL)groupIsExhausted:(SCDailyLimitGroup*)group {
    return [self remainingSecondsForGroup: group] <= 0 && group.dailyMinutes > 0;
}

+ (NSDate*)nextMidnightDate {
    NSCalendar* calendar = [NSCalendar currentCalendar];
    NSDate* startOfToday = [calendar startOfDayForDate: [NSDate date]];
    return [startOfToday dateByAddingTimeInterval: 86400];
}

#pragma mark - Notifications

- (void)postUsageDidChangeNotification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName: SCDailyLimitUsageDidChangeNotification object: self];
    });
}

- (void)notifyGroupExhausted:(SCDailyLimitGroup*)group {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName: SCDailyLimitGroupExhaustedNotification
                                                            object: self
                                                          userInfo: @{ @"GroupID": group.groupId }];
    });
}

- (void)notifyLowTimeWarningForGroup:(SCDailyLimitGroup*)group remainingSeconds:(NSTimeInterval)remaining {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSUserNotificationCenter* center = [NSUserNotificationCenter defaultUserNotificationCenter];
        NSUserNotification* note = [NSUserNotification new];
        note.title = [NSString stringWithFormat: @"%@ time is almost up", group.name.length ? group.name : @"Website"];
        int minutesLeft = (int)ceil(remaining / 60.0);
        note.informativeText = [NSString stringWithFormat: @"About %d minute%@ of %@ left today. When it runs out, those sites will be blocked until tomorrow.", minutesLeft, minutesLeft == 1 ? @"" : @"s", group.name.length ? group.name : @"this site group"];
        [center deliverNotification: note];
    });
}

#pragma mark - Sleep / lock observers

- (void)systemWillSleep:(NSNotification*)note {
    dispatch_async(trackingQueue, ^{ systemAsleep = YES; });
}
- (void)systemDidWake:(NSNotification*)note {
    dispatch_async(trackingQueue, ^{ systemAsleep = NO; });
}
- (void)screenLockStateChanged:(NSNotification*)note {
    BOOL locked = [note.name isEqualToString: @"com.apple.screenIsLocked"];
    dispatch_async(trackingQueue, ^{ screenLocked = locked; });
}

@end
