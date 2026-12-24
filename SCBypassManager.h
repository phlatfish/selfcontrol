//
//  SCBypassManager.h
//  SelfControl
//
//  Implements the daily bypass code: a 32-character random code generated
//  each day, written to a text file in the user's Documents folder. The only
//  way to lift an active block early is to type that code by hand into the
//  bypass dialog, which suspends the block for exactly 12 minutes.
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCBypassManager : NSObject

+ (instancetype)sharedManager;

// how long a successful bypass lasts, in seconds (exactly 12 minutes)
+ (NSTimeInterval)bypassDurationSeconds;

// the code for today, generating a new one if the day has rolled over
- (NSString*)todaysCode;

// ensures the code file exists in ~/Documents and the daemon knows today's code hash
- (void)ensureTodaysCodeFile;

// the URL of the code file in the user's Documents folder
- (NSURL*)codeFileURL;

// shows the bypass dialog window (creates it if needed)
- (void)showBypassWindow;

// forces generation of a brand-new code for today
- (void)regenerateCodeForToday;

// validates a typed code against today's code and asks the daemon to
// suspend the block for bypassDurationSeconds. The daemon performs the
// authoritative check; this is just the client side of the exchange.
- (void)bypassWithTypedCode:(NSString*)typedCode completion:(void(^)(NSError* _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
