//
//  SCMenuBarController.h
//  SelfControl
//
//  Menu bar status item showing remaining daily time and active blocks.
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol SCMenuBarControllerDelegate <NSObject>
- (void)menuBarShowMainWindow:(id)sender;
- (void)menuBarShowDailyLimitsWindow:(id)sender;
- (void)menuBarShowBypassWindow:(id)sender;
@end

@interface SCMenuBarController : NSObject

@property (nonatomic, weak) id<SCMenuBarControllerDelegate> delegate;

- (instancetype)init;
- (void)refreshStatusItem;

@end

NS_ASSUME_NONNULL_END
