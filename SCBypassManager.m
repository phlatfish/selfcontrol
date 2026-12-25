//
//  SCBypassManager.m
//  SelfControl
//

#import "SCBypassManager.h"
#import "SCXPCClient.h"
#import "SCDailyLimitManager.h"
#import "SCSettings.h"
#import "SCUIUtilities.h"
#import <Security/Security.h>

static NSString* const kBypassCodeDefaultsKey = @"DailyBypassCode";
static NSString* const kBypassCodeDayDefaultsKey = @"DailyBypassCodeDay";
static NSString* const kBypassCodeFileName = @"SelfControl-Bypass-Code.txt";

// unambiguous alphabet: no 0/O, 1/I/L
static NSString* const kBypassCodeAlphabet = @"ABCDEFGHJKMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";

#pragma mark - Paste-proof text field machinery

// A field editor that refuses all paste/drag-drop input, so the bypass code
// must be typed out by hand.
@interface SCNoPasteFieldEditor : NSTextView
@end

@implementation SCNoPasteFieldEditor

- (void)paste:(id)sender { /* intentionally ignored */ }
- (void)pasteAsPlainText:(id)sender { /* intentionally ignored */ }
- (void)cut:(id)sender { /* intentionally ignored */ }
- (void)copy:(id)sender { /* intentionally ignored */ }
- (BOOL)readSelectionFromPasteboard:(NSPasteboard*)pboard type:(NSString*)type { return NO; }
- (BOOL)readSelectionFromPasteboard:(NSPasteboard*)pboard { return NO; }

@end

// A window that vends our no-paste field editor for text fields.
@interface SCNoPasteWindow : NSWindow
@end

@implementation SCNoPasteWindow

- (id)fieldEditor:(BOOL)createFlag forObject:(id)anObject {
    if ([anObject isKindOfClass: [NSTextField class]]) {
        static NSTextView* sharedEditor = nil;
        if (sharedEditor == nil) {
            sharedEditor = [[SCNoPasteFieldEditor alloc] init];
            // the code must be typed exactly — disable anything that could
            // silently alter it (autocorrect, smart quotes/dashes, completion)
            sharedEditor.automaticSpellingCorrectionEnabled = NO;
            sharedEditor.automaticTextReplacementEnabled = NO;
            sharedEditor.automaticQuoteSubstitutionEnabled = NO;
            sharedEditor.automaticDashSubstitutionEnabled = NO;
            sharedEditor.automaticTextCompletionEnabled = NO;
            sharedEditor.automaticDataDetectionEnabled = NO;
        }
        [sharedEditor setDelegate: anObject];
        return sharedEditor;
    }
    return [super fieldEditor: createFlag forObject: anObject];
}

@end

#pragma mark - Bypass window controller (programmatic UI)

@interface SCBypassWindowController : NSWindowController <NSTextFieldDelegate> {
    NSTextField* codeField;
    NSTextField* revealedCodeLabel;
    NSButton* revealCodeToggle;
    NSButton* unblockButton;
    NSTextField* statusLabel;
    SCBypassManager* manager;
}
@end

@implementation SCBypassWindowController

- (instancetype)initWithManager:(SCBypassManager*)theManager {
    NSRect frame = NSMakeRect(0, 0, 460, 250);
    NSWindow* window = [[SCNoPasteWindow alloc] initWithContentRect: frame
                                                         styleMask: (NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                                                           backing: NSBackingStoreBuffered
                                                             defer: NO];
    window.title = @"Emergency Bypass";
    [window center];

    if (self = [super initWithWindow: window]) {
        manager = theManager;
        [self buildUI];

        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(windowDidBecomeKey:)
                                                     name: NSWindowDidBecomeKeyNotification
                                                   object: window];
    }
    return self;
}

- (void)buildUI {
    NSView* content = self.window.contentView;
    NSFont* bodyFont = [NSFont systemFontOfSize: 13];
    NSFont* smallFont = [NSFont systemFontOfSize: 11];

    NSTextField* intro = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 185, 420, 45)];
    intro.editable = NO;
    intro.bezeled = NO;
    intro.drawsBackground = NO;
    intro.font = smallFont;
    intro.stringValue = @"If you're in crisis and need access right now, type the bypass code from your Documents folder. This lifts all blocking — focus mode and daily limits — for exactly 12 minutes, then it comes back on automatically. The code changes every day and must be typed by hand — pasting is disabled.";
    intro.maximumNumberOfLines = 3;
    [content addSubview: intro];

    NSTextField* label = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 150, 120, 20)];
    label.editable = NO;
    label.bezeled = NO;
    label.drawsBackground = NO;
    label.font = bodyFont;
    label.stringValue = @"Bypass code:";
    [content addSubview: label];

    codeField = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 118, 300, 28)];
    codeField.font = [NSFont monospacedSystemFontOfSize: 16 weight: NSFontWeightRegular];
    codeField.placeholderString = @"Type 32-character code";
    codeField.delegate = self;
    codeField.automaticTextCompletionEnabled = NO;
    // also block drag-and-drop text insertion
    [codeField registerForDraggedTypes: @[]];
    [content addSubview: codeField];

    // shows today's code under the field so it can be compared while typing
    revealedCodeLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 88, 420, 24)];
    revealedCodeLabel.editable = NO;
    revealedCodeLabel.bezeled = NO;
    revealedCodeLabel.drawsBackground = NO;
    revealedCodeLabel.font = [NSFont monospacedSystemFontOfSize: 12 weight: NSFontWeightRegular];
    revealedCodeLabel.textColor = [NSColor secondaryLabelColor];
    revealedCodeLabel.stringValue = @"";
    revealedCodeLabel.hidden = YES;
    [content addSubview: revealedCodeLabel];

    unblockButton = [[NSButton alloc] initWithFrame: NSMakeRect(330, 115, 110, 32)];
    unblockButton.title = @"Unblock 12 min";
    unblockButton.bezelStyle = NSBezelStyleRounded;
    unblockButton.target = self;
    unblockButton.action = @selector(unblockClicked:);
    [content addSubview: unblockButton];

    NSButton* revealButton = [[NSButton alloc] initWithFrame: NSMakeRect(20, 56, 140, 26)];
    revealButton.title = @"Show code file…";
    revealButton.bezelStyle = NSBezelStyleRounded;
    revealButton.target = self;
    revealButton.action = @selector(revealCodeFile:);
    [content addSubview: revealButton];

    NSButton* regenButton = [[NSButton alloc] initWithFrame: NSMakeRect(170, 56, 140, 26)];
    regenButton.title = @"New code today";
    regenButton.bezelStyle = NSBezelStyleRounded;
    regenButton.target = self;
    regenButton.action = @selector(regenerateCode:);
    [content addSubview: regenButton];

    revealCodeToggle = [[NSButton alloc] initWithFrame: NSMakeRect(310, 56, 110, 26)];
    revealCodeToggle.title = @"Show code";
    revealCodeToggle.bezelStyle = NSBezelStyleRounded;
    revealCodeToggle.target = self;
    revealCodeToggle.action = @selector(toggleRevealCode:);
    [content addSubview: revealCodeToggle];

    statusLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 24, 420, 22)];
    statusLabel.editable = NO;
    statusLabel.bezeled = NO;
    statusLabel.drawsBackground = NO;
    statusLabel.font = smallFont;
    statusLabel.textColor = [NSColor secondaryLabelColor];
    statusLabel.stringValue = @"";
    [content addSubview: statusLabel];
}

- (void)windowDidBecomeKey:(NSNotification*)notification {
    [codeField selectText: nil];
}

- (void)setStatus:(NSString*)text {
    statusLabel.stringValue = text ?: @"";
}

- (void)unblockClicked:(id)sender {
    NSString* typedCode = [[codeField.stringValue componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                           componentsJoinedByString: @""];
    NSString* realCode = [manager todaysCode];

    // quick local sanity check so obvious typos don't hit the daemon
    if (typedCode.length != realCode.length) {
        [self setStatus: @"That doesn't look like today's code. Check the file in your Documents folder."];
        NSBeep();
        return;
    }

    unblockButton.enabled = NO;
    [self setStatus: @"Verifying with SelfControl daemon…"];

    [manager bypassWithTypedCode: typedCode completion:^(NSError* _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self->unblockButton.enabled = YES;
            if (error != nil) {
                [self setStatus: [NSString stringWithFormat: @"Bypass failed: %@", error.localizedDescription]];
                NSBeep();
            } else {
                [self setStatus: @"Block lifted for 12 minutes. It will come back on automatically."];
                self->codeField.stringValue = @"";
            }
        });
    }];
}

- (void)revealCodeFile:(id)sender {
    NSURL* fileURL = [manager codeFileURL];
    if (![[NSFileManager defaultManager] fileExistsAtPath: fileURL.path]) {
        [manager ensureTodaysCodeFile];
    }
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs: @[fileURL]];
}

- (void)regenerateCode:(id)sender {
    [manager regenerateCodeForToday];
    [self setStatus: @"New code generated and written to your Documents folder."];
}

- (void)toggleRevealCode:(id)sender {
    BOOL revealing = revealedCodeLabel.hidden;
    revealedCodeLabel.hidden = !revealing;
    revealCodeToggle.title = revealing ? @"Hide code" : @"Show code";
    if (revealing) {
        revealedCodeLabel.stringValue = [manager todaysCode];
    }
}

@end

#pragma mark - SCBypassManager

@interface SCBypassManager () {
    SCBypassWindowController* bypassWindowController;
    SCXPCClient* xpc;
}
@end

@implementation SCBypassManager

+ (instancetype)sharedManager {
    static SCBypassManager* manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[SCBypassManager alloc] init];
    });
    return manager;
}

+ (NSTimeInterval)bypassDurationSeconds {
    return 12.0 * 60.0; // exactly 12 minutes
}

- (instancetype)init {
    if (self = [super init]) {
        xpc = [SCXPCClient new];
        // connectToHelperTool asserts it's on the main thread
        if ([NSThread isMainThread]) {
            [xpc connectToHelperTool];
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [xpc connectToHelperTool];
            });
        }
    }
    return self;
}

- (NSUserDefaults*)defaults {
    return [NSUserDefaults standardUserDefaults];
}

+ (NSString*)todayKey {
    return [SCDailyLimitManager dayKeyForDate: [NSDate date]];
}

// generates a cryptographically-random 32-character code
+ (NSString*)generateRandomCode {
    NSUInteger length = 32;
    NSMutableString* code = [NSMutableString stringWithCapacity: length];
    uint8_t randomBytes[32];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(randomBytes), randomBytes) != errSecSuccess) {
        // fall back to arc4random if SecRandom fails (shouldn't happen)
        for (int i = 0; i < 32; i++) randomBytes[i] = (uint8_t)arc4random();
    }
    for (NSUInteger i = 0; i < length; i++) {
        [code appendFormat: @"%c", [kBypassCodeAlphabet characterAtIndex: randomBytes[i % sizeof(randomBytes)] % kBypassCodeAlphabet.length]];
    }
    return code;
}

- (NSString*)todaysCode {
    NSString* storedDay = [self.defaults stringForKey: kBypassCodeDayDefaultsKey];
    NSString* today = [SCBypassManager todayKey];

    if (![storedDay isEqualToString: today]) {
        // day rolled over: generate a fresh code for today
        NSString* newCode = [SCBypassManager generateRandomCode];
        [self.defaults setObject: newCode forKey: kBypassCodeDefaultsKey];
        [self.defaults setObject: today forKey: kBypassCodeDayDefaultsKey];
        [self.defaults synchronize];
    }

    return [self.defaults stringForKey: kBypassCodeDefaultsKey];
}

- (void)regenerateCodeForToday {
    NSString* newCode = [SCBypassManager generateRandomCode];
    [self.defaults setObject: newCode forKey: kBypassCodeDefaultsKey];
    [self.defaults setObject: [SCBypassManager todayKey] forKey: kBypassCodeDayDefaultsKey];
    [self.defaults synchronize];
    [self writeCodeFileWithCode: newCode];
    [self registerCodeWithDaemon: newCode];
}

- (NSURL*)codeFileURL {
    NSURL* documentsURL = [[[NSFileManager defaultManager] URLsForDirectory: NSDocumentDirectory
                                                                 inDomains: NSUserDomainMask] firstObject];
    return [documentsURL URLByAppendingPathComponent: kBypassCodeFileName];
}

- (void)writeCodeFileWithCode:(NSString*)code {
    NSURL* fileURL = [self codeFileURL];

    NSString* contents = [NSString stringWithFormat:
        @"SelfControl Emergency Bypass Code\n"
         @"=============================\n\n"
         @"%@\n\n"
         @"This code is valid for today only (%@) and changes every day.\n"
         @"To use it: open SelfControl, choose \"Emergency Bypass\" from the menu bar icon,\n"
         @"and TYPE this code by hand (paste is disabled). It lifts all blocking for exactly 12 minutes.\n",
        code, [SCBypassManager todayKey]];

    NSError* error = nil;
    BOOL success = [contents writeToURL: fileURL
                                atomically: YES
                                  encoding: NSUTF8StringEncoding
                                     error: &error];
    if (!success) {
        NSLog(@"SCBypassManager: failed to write code file: %@", error);
    }
}

- (void)ensureTodaysCodeFile {
    NSString* code = [self todaysCode];
    [self writeCodeFileWithCode: code];
    [self registerCodeWithDaemon: code];
}

- (void)registerCodeWithDaemon:(NSString*)code {
    [xpc registerDailyBypassCode: code reply:^(NSError* _Nullable error) {
        if (error != nil) {
            // the daemon may simply not be installed yet (no block has ever run);
            // we'll retry next time ensureTodaysCodeFile is called
            NSLog(@"SCBypassManager: failed to register bypass code with daemon: %@", error);
        }
    }];
}

- (void)bypassWithTypedCode:(NSString*)typedCode completion:(void(^)(NSError* _Nullable))completion {
    NSString* realCode = [self todaysCode];

    // ignore any whitespace the user may have accidentally typed
    typedCode = [[typedCode componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                 componentsJoinedByString: @""];

    if (typedCode.length != realCode.length) {
        completion([NSError errorWithDomain: @"org.eyebeam.SelfControl" code: 1001
                                    userInfo: @{@"NSLocalizedDescriptionKey": @"Incorrect code length."}]);
        return;
    }

    // the daemon is the authority on whether the code is correct;
    // it compares a hash of the typed code against today's registered code
    [xpc bypassBlockWithCode: typedCode
                      seconds: [SCBypassManager bypassDurationSeconds]
                       reply:^(NSError* _Nullable error) {
        completion(error);
    }];
}

- (void)showBypassWindow {
    if (bypassWindowController == nil) {
        bypassWindowController = [[SCBypassWindowController alloc] initWithManager: self];
    }
    [bypassWindowController showWindow: nil];
    [bypassWindowController.window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
}

@end
