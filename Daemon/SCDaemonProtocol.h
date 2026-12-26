//
//  SCDaemonProtocol.h
//  selfcontrold
//
//  Created by Charlie Stigler on 5/30/20.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@protocol SCDaemonProtocol <NSObject>

// XPC method to start block
- (void)startBlockWithControllingUID:(uid_t)controllingUID blocklist:(NSArray<NSString*>*)blocklist isAllowlist:(BOOL)isAllowlist endDate:(NSDate*)endDate blockSettings:(NSDictionary*)blockSettings authorization:(NSData *)authData reply:(void(^)(NSError* error))reply;

// XPC method to add to blocklist
- (void)updateBlocklist:(NSArray<NSString*>*)newBlocklist authorization:(NSData *)authData reply:(void(^)(NSError* error))reply;

// XPC method to extend block
- (void)updateBlockEndDate:(NSDate*)newEndDate authorization:(NSData *)authData reply:(void(^)(NSError* error))reply;

// XPC method to get version of the installed daemon
- (void)getVersionWithReply:(void(^)(NSString * version))reply;

// XPC method to get the build hash of the installed daemon (used to detect stale helpers)
- (void)getBuildHashWithReply:(void(^)(NSString * buildHash))reply;

// XPC method to register today's daily bypass code (stores a hash only)
- (void)registerDailyBypassCode:(NSString*)code authorization:(NSData *)authData reply:(void(^)(NSError* error))reply;

// XPC method to temporarily lift the block using the daily bypass code
- (void)bypassBlockWithCode:(NSString*)code seconds:(NSTimeInterval)seconds authorization:(NSData *)authData reply:(void(^)(NSError* error))reply;

@end

NS_ASSUME_NONNULL_END
