//
//  SCDailyLimitManager.h
//  SelfControl
//
//  Tracks "active" time spent on user-configured groups of websites
//  and triggers a system-level block when a group's daily budget runs out.
//
//  Time is only counted when:
//   - the frontmost app is a supported browser, AND
//   - the active tab's URL matches one of the group's domains, AND
//   - the user is not idle (no keyboard/mouse input for a while), AND
//   - the Mac is not asleep or the screen is not locked.
//

#import <Foundation/Foundation.h>
#import "SCDailyLimitGroup.h"

NS_ASSUME_NONNULL_BEGIN

// posted (on the main thread) whenever tracked usage changes
extern NSString* const SCDailyLimitUsageDidChangeNotification;

// posted (on the main thread) when a group's daily budget has been exhausted
// userInfo[@"GroupID"] contains the exhausted group's ID
extern NSString* const SCDailyLimitGroupExhaustedNotification;

@interface SCDailyLimitManager : NSObject

+ (instancetype)sharedManager;

// begins (or resumes) the tracking timer; safe to call multiple times
- (void)startTracking;
- (void)stopTracking;

// group management (persisted to user defaults)
- (NSArray<SCDailyLimitGroup*>*)groups;
- (void)addGroup:(SCDailyLimitGroup*)group;
- (void)removeGroupWithID:(NSString*)groupId;
- (void)updateGroup:(SCDailyLimitGroup*)group;
- (nullable SCDailyLimitGroup*)groupWithID:(NSString*)groupId;

// usage queries (seconds counted today, local time)
- (NSTimeInterval)secondsUsedTodayForGroup:(SCDailyLimitGroup*)group;
- (NSTimeInterval)remainingSecondsForGroup:(SCDailyLimitGroup*)group;
- (BOOL)groupIsExhausted:(SCDailyLimitGroup*)group;

// the date at which today's blocks should end (next local midnight)
+ (NSDate*)nextMidnightDate;

// "yyyy-MM-dd" key for a date in the local timezone
+ (NSString*)dayKeyForDate:(NSDate*)date;

@end

NS_ASSUME_NONNULL_END
