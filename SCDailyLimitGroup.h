//
//  SCDailyLimitGroup.h
//  SelfControl
//
//  Model object representing a group of websites that shares
//  a single daily "active time" budget.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString* const SCDailyLimitGroupIDKey;
extern NSString* const SCDailyLimitGroupNameKey;
extern NSString* const SCDailyLimitGroupDomainsKey;
extern NSString* const SCDailyLimitGroupDailyMinutesKey;
extern NSString* const SCDailyLimitGroupEnabledKey;

@interface SCDailyLimitGroup : NSObject

@property (nonatomic, copy) NSString* groupId;
@property (nonatomic, copy) NSString* name;
@property (nonatomic, copy) NSArray<NSString*>* domains;
@property (nonatomic) NSInteger dailyMinutes;
@property (nonatomic) BOOL enabled;

+ (instancetype)groupWithName:(NSString*)name domains:(NSArray<NSString*>*)domains dailyMinutes:(NSInteger)dailyMinutes;

- (NSDictionary*)dictionaryRepresentation;
+ (nullable instancetype)groupFromDictionary:(NSDictionary*)dict;

// returns YES if the given hostname (from a URL) is covered by this group
- (BOOL)domainMatchesHost:(NSString*)host;

// returns YES if the given URL string's host is covered by this group
- (BOOL)groupMatchesURLString:(NSString*)urlString;

@end

NS_ASSUME_NONNULL_END
