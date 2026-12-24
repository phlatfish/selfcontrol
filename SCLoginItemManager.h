//
//  SCLoginItemManager.h
//  SelfControl
//
//  Manages the LaunchAgent that keeps the SelfControl tracking agent
//  running in the background whenever the user logs in.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCLoginItemManager : NSObject

+ (instancetype)sharedManager;

// whether the launch-at-login agent is currently enabled
- (BOOL)launchAtLoginEnabled;

// enables or disables the launch agent
- (void)setLaunchAtLoginEnabled:(BOOL)enabled;

// makes sure the on-disk agent plist matches the current app location
// and that launchd state matches the enabled flag; call at app launch
- (void)synchronizeAgent;

@end

NS_ASSUME_NONNULL_END
