//
//  SCDailyLimitGroup.m
//  SelfControl
//

#import "SCDailyLimitGroup.h"

NSString* const SCDailyLimitGroupIDKey = @"GroupID";
NSString* const SCDailyLimitGroupNameKey = @"Name";
NSString* const SCDailyLimitGroupDomainsKey = @"Domains";
NSString* const SCDailyLimitGroupDailyMinutesKey = @"DailyMinutes";
NSString* const SCDailyLimitGroupEnabledKey = @"Enabled";

@implementation SCDailyLimitGroup

+ (instancetype)groupWithName:(NSString*)name domains:(NSArray<NSString*>*)domains dailyMinutes:(NSInteger)dailyMinutes {
    SCDailyLimitGroup* group = [SCDailyLimitGroup new];
    group.groupId = [[NSUUID UUID] UUIDString];
    group.name = name;
    group.domains = domains;
    group.dailyMinutes = dailyMinutes;
    group.enabled = YES;
    return group;
}

- (NSDictionary*)dictionaryRepresentation {
    return @{
        SCDailyLimitGroupIDKey: self.groupId ?: @"",
        SCDailyLimitGroupNameKey: self.name ?: @"",
        SCDailyLimitGroupDomainsKey: self.domains ?: @[],
        SCDailyLimitGroupDailyMinutesKey: @(self.dailyMinutes),
        SCDailyLimitGroupEnabledKey: @(self.enabled)
    };
}

+ (nullable instancetype)groupFromDictionary:(NSDictionary*)dict {
    if (![dict isKindOfClass: [NSDictionary class]]) return nil;

    SCDailyLimitGroup* group = [SCDailyLimitGroup new];
    group.groupId = [dict[SCDailyLimitGroupIDKey] isKindOfClass: [NSString class]] ? dict[SCDailyLimitGroupIDKey] : [[NSUUID UUID] UUIDString];
    group.name = [dict[SCDailyLimitGroupNameKey] isKindOfClass: [NSString class]] ? dict[SCDailyLimitGroupNameKey] : @"";
    group.domains = [dict[SCDailyLimitGroupDomainsKey] isKindOfClass: [NSArray class]] ? dict[SCDailyLimitGroupDomainsKey] : @[];
    group.dailyMinutes = [dict[SCDailyLimitGroupDailyMinutesKey] respondsToSelector: @selector(integerValue)] ? [dict[SCDailyLimitGroupDailyMinutesKey] integerValue] : 0;
    group.enabled = [dict[SCDailyLimitGroupEnabledKey] respondsToSelector: @selector(boolValue)] ? [dict[SCDailyLimitGroupEnabledKey] boolValue] : YES;

    return group;
}

- (BOOL)domainMatchesHost:(NSString*)host {
    if (host == nil || host.length == 0) return NO;

    NSString* normalizedHost = [[host lowercaseString] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    // strip a leading "www." so "www.reddit.com" matches a "reddit.com" rule
    // (the suffix check below would handle it anyway, but be explicit)
    if ([normalizedHost hasPrefix: @"www."]) {
        normalizedHost = [normalizedHost substringFromIndex: 4];
    }

    for (NSString* rawDomain in self.domains) {
        if (![rawDomain isKindOfClass: [NSString class]]) continue;

        NSString* domain = [[rawDomain lowercaseString] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        // allow users to enter domains with a scheme or path; strip to bare host
        if ([domain containsString: @"://"]) {
            NSURL* domainURL = [NSURL URLWithString: domain];
            domain = domainURL.host ?: domain;
        }
        domain = [domain componentsSeparatedByString: @"/"][0];
        if ([domain hasPrefix: @"*."]) {
            domain = [domain substringFromIndex: 2];
        }
        if (domain.length == 0) continue;

        if ([normalizedHost isEqualToString: domain] || [normalizedHost hasSuffix: [@"." stringByAppendingString: domain]]) {
            return YES;
        }
    }

    return NO;
}

- (BOOL)groupMatchesURLString:(NSString*)urlString {
    NSURL* url = [NSURL URLWithString: urlString];
    return [self domainMatchesHost: url.host];
}

@end
