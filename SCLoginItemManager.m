//
//  SCLoginItemManager.m
//  SelfControl
//

#import "SCLoginItemManager.h"
#import <unistd.h>

static NSString* const kLaunchAtLoginDefaultsKey = @"LaunchAtLoginEnabled";
static NSString* const kAgentLabel = @"org.eyebeam.SelfControl.agent";

@implementation SCLoginItemManager

+ (instancetype)sharedManager {
    static SCLoginItemManager* manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[SCLoginItemManager alloc] init];
    });
    return manager;
}

- (NSUserDefaults*)defaults {
    return [NSUserDefaults standardUserDefaults];
}

- (NSString*)agentPlistPath {
    NSString* launchAgentsDir = [NSHomeDirectory() stringByAppendingPathComponent: @"Library/LaunchAgents"];
    return [launchAgentsDir stringByAppendingPathComponent: [kAgentLabel stringByAppendingString: @".plist"]];
}

- (NSString*)appExecutablePath {
    return [[NSBundle mainBundle] executablePath];
}

- (void)writeAgentPlist {
    NSString* plistPath = [self agentPlistPath];
    NSDictionary* plist = @{
        @"Label": kAgentLabel,
        @"ProgramArguments": @[ [self appExecutablePath] ],
        @"RunAtLoad": @YES,
        @"KeepAlive": @NO
    };

    NSError* error = nil;
    NSData* data = [NSPropertyListSerialization dataWithPropertyList: plist
                                                               format: NSPropertyListXMLFormat_v1_0
                                                              options: 0
                                                                error: &error];
    if (data == nil) {
        NSLog(@"SCLoginItemManager: failed to serialize agent plist: %@", error);
        return;
    }

    [[NSFileManager defaultManager] createDirectoryAtPath: [plistPath stringByDeletingLastPathComponent]
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: nil];
    [data writeToFile: plistPath atomically: YES];
}

- (void)removeAgentPlist {
    [[NSFileManager defaultManager] removeItemAtPath: [self agentPlistPath] error: nil];
}

- (void)runLaunchctl:(NSArray<NSString*>*)arguments {
    NSTask* task = [[NSTask alloc] init];
    task.launchPath = @"/bin/launchctl";
    task.arguments = arguments;
    [task launch];
    [task waitUntilExit];
}

- (BOOL)agentIsLoaded {
    // cheap check: does launchctl know about our label in the gui domain?
    NSString* guiDomain = [NSString stringWithFormat: @"gui/%d", getuid()];
    NSTask* task = [[NSTask alloc] init];
    task.launchPath = @"/bin/launchctl";
    task.arguments = @[@"print", [NSString stringWithFormat: @"%@/%@", guiDomain, kAgentLabel]];

    NSPipe* pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    task.standardError = pipe;
    [task launch];
    [task waitUntilExit];

    return task.terminationStatus == 0;
}

- (BOOL)launchAtLoginEnabled {
    // default to YES: the tracking agent should run in the background
    NSNumber* value = [self.defaults objectForKey: kLaunchAtLoginDefaultsKey];
    if (value == nil) return YES;
    return [value boolValue];
}

- (void)setLaunchAtLoginEnabled:(BOOL)enabled {
    [self.defaults setBool: enabled forKey: kLaunchAtLoginDefaultsKey];
    [self.defaults synchronize];

    if (enabled) {
        [self writeAgentPlist];
        [self loadAgent];
    } else {
        [self unloadAgent];
        [self removeAgentPlist];
    }
}

- (void)loadAgent {
    NSString* plistPath = [self agentPlistPath];
    NSString* guiDomain = [NSString stringWithFormat: @"gui/%d", getuid()];

    // bootout first so re-enabling picks up the new plist cleanly
    [self runLaunchctl: @[@"bootout", [NSString stringWithFormat: @"%@/%@", guiDomain, kAgentLabel]]];
    [self runLaunchctl: @[@"bootstrap", guiDomain, plistPath]];
}

- (void)unloadAgent {
    NSString* guiDomain = [NSString stringWithFormat: @"gui/%d", getuid()];
    [self runLaunchctl: @[@"bootout", [NSString stringWithFormat: @"%@/%@", guiDomain, kAgentLabel]]];
}

- (void)synchronizeAgent {
    if ([self launchAtLoginEnabled]) {
        // make sure the plist exists and points at the current executable
        // (the app may have been moved, e.g. into /Applications)
        [self writeAgentPlist];
        if (![self agentIsLoaded]) {
            [self loadAgent];
        }
    } else {
        if ([self agentIsLoaded]) {
            [self unloadAgent];
        }
        [self removeAgentPlist];
    }
}

@end
