//
//  SCDailyLimitsWindowController.m
//  SelfControl
//

#import "SCDailyLimitsWindowController.h"
#import "SCDailyLimitManager.h"
#import "SCDailyLimitGroup.h"
#import "SCLoginItemManager.h"
#import "SCBypassManager.h"

static NSString* timeLeftString(NSTimeInterval seconds) {
    int totalMinutes = (int)floor(seconds / 60.0);
    if (totalMinutes >= 60) {
        return [NSString stringWithFormat: @"%dh %dm", totalMinutes / 60, totalMinutes % 60];
    } else if (totalMinutes > 0) {
        return [NSString stringWithFormat: @"%dm", totalMinutes];
    }
    return @"0m";
}

@interface SCGroupEnabledCheckbox : NSButton
@property (nonatomic, copy) NSString* groupId;
@end

@implementation SCGroupEnabledCheckbox
@end

@interface SCDailyLimitsWindowController () {
    NSTableView* tableView;
    NSTextField* nameField;
    NSTextField* domainsField;
    NSTextField* minutesField;
    NSButton* addButton;
    NSButton* deleteButton;
    NSButton* launchAtLoginCheckbox;
    NSTextField* infoLabel;
}
@end

@implementation SCDailyLimitsWindowController

- (instancetype)init {
    NSRect frame = NSMakeRect(0, 0, 640, 500);
    NSWindow* window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: (NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    window.title = @"Daily Website Limits";
    [window center];

    if (self = [super initWithWindow: window]) {
        [self buildUI];

        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(reloadTable)
                                                     name: SCDailyLimitUsageDidChangeNotification
                                                   object: nil];
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(tableViewSelectionDidChange:)
                                                     name: NSTableViewSelectionDidChangeNotification
                                                   object: tableView];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
}

- (void)buildUI {
    NSView* content = self.window.contentView;
    NSFont* smallFont = [NSFont systemFontOfSize: 11];

    // ---- table ----
    NSScrollView* scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(20, 140, 600, 320)];
    scrollView.hasVerticalScroller = YES;
    scrollView.borderType = NSBezelBorder;
    scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    tableView = [[NSTableView alloc] initWithFrame: scrollView.bounds];
    tableView.dataSource = self;
    tableView.delegate = self;

    [self addColumn: @"Name" identifier: @"Name" width: 140];
    [self addColumn: @"Websites" identifier: @"Domains" width: 200];
    [self addColumn: @"Limit" identifier: @"Limit" width: 90];
    [self addColumn: @"Left Today" identifier: @"Left" width: 90];
    [self addColumn: @"On" identifier: @"On" width: 50];

    scrollView.documentView = tableView;
    [content addSubview: scrollView];

    // ---- add-row controls ----
    NSTextField* addLabel = [self makeLabel: @"Add limit:" frame: NSMakeRect(20, 115, 70, 20)];
    [content addSubview: addLabel];

    nameField = [[NSTextField alloc] initWithFrame: NSMakeRect(95, 112, 130, 24)];
    nameField.placeholderString = @"Name (e.g. Social)";
    [content addSubview: nameField];

    domainsField = [[NSTextField alloc] initWithFrame: NSMakeRect(235, 112, 220, 24)];
    domainsField.placeholderString = @"reddit.com, twitter.com";
    [content addSubview: domainsField];

    minutesField = [[NSTextField alloc] initWithFrame: NSMakeRect(465, 112, 60, 24)];
    minutesField.placeholderString = @"30";
    [content addSubview: minutesField];

    addButton = [[NSButton alloc] initWithFrame: NSMakeRect(535, 110, 85, 28)];
    addButton.title = @"Add";
    addButton.bezelStyle = NSBezelStyleRounded;
    addButton.target = self;
    addButton.action = @selector(addGroup:);
    [content addSubview: addButton];

    deleteButton = [[NSButton alloc] initWithFrame: NSMakeRect(20, 75, 90, 26)];
    deleteButton.title = @"Delete";
    deleteButton.bezelStyle = NSBezelStyleRounded;
    deleteButton.target = self;
    deleteButton.action = @selector(deleteSelectedGroup:);
    deleteButton.enabled = NO;
    [content addSubview: deleteButton];

    launchAtLoginCheckbox = [[NSButton alloc] initWithFrame: NSMakeRect(120, 75, 200, 26)];
    launchAtLoginCheckbox.title = @"Launch at login";
    launchAtLoginCheckbox.bezelStyle = NSBezelStyleRounded;
    launchAtLoginCheckbox.state = [[SCLoginItemManager sharedManager] launchAtLoginEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
    launchAtLoginCheckbox.target = self;
    launchAtLoginCheckbox.action = @selector(toggleLaunchAtLogin:);
    [content addSubview: launchAtLoginCheckbox];

    NSButton* bypassButton = [[NSButton alloc] initWithFrame: NSMakeRect(340, 75, 140, 26)];
    bypassButton.title = @"Emergency Bypass…";
    bypassButton.bezelStyle = NSBezelStyleRounded;
    bypassButton.target = self;
    bypassButton.action = @selector(showBypass:);
    [content addSubview: bypassButton];

    // ---- info label ----
    infoLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 45, 600, 20)];
    infoLabel.editable = NO;
    infoLabel.bezeled = NO;
    infoLabel.drawsBackground = NO;
    infoLabel.font = smallFont;
    infoLabel.textColor = [NSColor secondaryLabelColor];
    infoLabel.stringValue = @"Time only counts while a matching site is in the frontmost browser tab and you're active. Limits reset at midnight. Runs independently of Special Focus Mode.";
    [content addSubview: infoLabel];

    [self reloadTable];
}

- (NSTextField*)makeLabel:(NSString*)text frame:(NSRect)frame {
    NSTextField* label = [[NSTextField alloc] initWithFrame: frame];
    label.editable = NO;
    label.bezeled = NO;
    label.drawsBackground = NO;
    label.font = [NSFont systemFontOfSize: 11];
    label.stringValue = text;
    return label;
}

- (void)addColumn:(NSString*)title identifier:(NSString*)identifier width:(CGFloat)width {
    NSTableColumn* column = [[NSTableColumn alloc] initWithIdentifier: identifier];
    column.title = title;
    column.width = width;
    column.minWidth = 40;
    column.maxWidth = 400;
    [tableView addTableColumn: column];
}

#pragma mark - Data source

- (NSInteger)numberOfRowsInTableView:(NSTableView*)tableView {
    return (NSInteger)[[SCDailyLimitManager sharedManager] groups].count;
}

- (NSView*)tableView:(NSTableView*)tableView viewForTableColumn:(NSTableColumn*)tableColumn row:(NSInteger)row {
    NSArray<SCDailyLimitGroup*>* groups = [[SCDailyLimitManager sharedManager] groups];
    if (row < 0 || row >= (NSInteger)groups.count) return nil;
    SCDailyLimitGroup* group = groups[row];

    NSString* identifier = tableColumn.identifier;

    if ([identifier isEqualToString: @"On"]) {
        SCGroupEnabledCheckbox* checkbox = [tableView makeViewWithIdentifier: @"OnCheckbox" owner: self];
        if (checkbox == nil) {
            checkbox = [[SCGroupEnabledCheckbox alloc] initWithFrame: NSZeroRect];
            checkbox.identifier = @"OnCheckbox";
            checkbox.bezelStyle = NSBezelStyleRounded;
            checkbox.target = self;
            checkbox.action = @selector(enabledCheckboxChanged:);
        }
        checkbox.groupId = group.groupId;
        checkbox.state = group.enabled ? NSControlStateValueOn : NSControlStateValueOff;
        return checkbox;
    }

    NSTextField* field = [tableView makeViewWithIdentifier: identifier owner: self];
    if (field == nil) {
        field = [self makeRowLabel];
        field.identifier = identifier;
    }

    NSString* text = @"";
    if ([identifier isEqualToString: @"Name"]) {
        text = group.name;
    } else if ([identifier isEqualToString: @"Domains"]) {
        text = [group.domains componentsJoinedByString: @", "];
    } else if ([identifier isEqualToString: @"Limit"]) {
        text = [NSString stringWithFormat: @"%ld min", (long)group.dailyMinutes];
    } else if ([identifier isEqualToString: @"Left"]) {
        NSTimeInterval remaining = [[SCDailyLimitManager sharedManager] remainingSecondsForGroup: group];
        text = group.dailyMinutes > 0 ? timeLeftString(remaining) : @"—";
    }
    field.stringValue = text;
    return field;
}

- (NSTextField*)makeRowLabel {
    NSTextField* field = [[NSTextField alloc] initWithFrame: NSZeroRect];
    field.editable = NO;
    field.bezeled = NO;
    field.drawsBackground = NO;
    field.font = [NSFont systemFontOfSize: 12];
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    return field;
}

- (CGFloat)tableView:(NSTableView*)tableView heightOfRow:(NSInteger)row {
    return 24;
}

#pragma mark - Actions

- (void)reloadTable {
    [tableView reloadData];
    deleteButton.enabled = (tableView.selectedRow >= 0);
}

- (void)tableViewSelectionDidChange:(NSNotification*)notification {
    deleteButton.enabled = (tableView.selectedRow >= 0);
}

- (void)addGroup:(id)sender {
    NSString* name = [nameField.stringValue stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString* domainsRaw = domainsField.stringValue;
    NSInteger minutes = [minutesField.stringValue integerValue];

    if (name.length == 0 || minutes <= 0) {
        NSSound* beep = [NSSound soundNamed: @"Basso"];
        [beep play];
        return;
    }

    NSMutableArray<NSString*>* domains = [NSMutableArray array];
    for (NSString* piece in [domainsRaw componentsSeparatedByCharactersInSet: [NSCharacterSet characterSetWithCharactersInString: @", \n\t"]]) {
        NSString* domain = [piece stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (domain.length > 0) [domains addObject: domain];
    }
    if (domains.count == 0) {
        NSSound* beep = [NSSound soundNamed: @"Basso"];
        [beep play];
        return;
    }

    SCDailyLimitGroup* group = [SCDailyLimitGroup groupWithName: name domains: domains dailyMinutes: minutes];
    [[SCDailyLimitManager sharedManager] addGroup: group];

    nameField.stringValue = @"";
    domainsField.stringValue = @"";
    minutesField.stringValue = @"";
    [self reloadTable];
}

- (void)deleteSelectedGroup:(id)sender {
    NSInteger row = tableView.selectedRow;
    if (row < 0) return;

    NSArray<SCDailyLimitGroup*>* groups = [[SCDailyLimitManager sharedManager] groups];
    if (row >= (NSInteger)groups.count) return;

    [[SCDailyLimitManager sharedManager] removeGroupWithID: groups[row].groupId];
    [self reloadTable];
}

- (void)enabledCheckboxChanged:(SCGroupEnabledCheckbox*)sender {
    if (sender.groupId == nil) return;

    SCDailyLimitGroup* group = [[SCDailyLimitManager sharedManager] groupWithID: sender.groupId];
    if (group == nil) return;

    group.enabled = (sender.state == NSControlStateValueOn);
    [[SCDailyLimitManager sharedManager] updateGroup: group];
    [self reloadTable];
}

- (void)toggleLaunchAtLogin:(NSButton*)sender {
    [[SCLoginItemManager sharedManager] setLaunchAtLoginEnabled: (sender.state == NSControlStateValueOn)];
}

- (void)showBypass:(id)sender {
    [[SCBypassManager sharedManager] showBypassWindow];
}

@end
