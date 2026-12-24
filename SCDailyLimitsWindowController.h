//
//  SCDailyLimitsWindowController.h
//  SelfControl
//
//  Window for managing daily active-time limit groups.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCDailyLimitsWindowController : NSWindowController <NSTableViewDataSource, NSTableViewDelegate>

- (instancetype)init;

@end

NS_ASSUME_NONNULL_END
