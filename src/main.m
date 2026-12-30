#import <Cocoa/Cocoa.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

static NSString *FormatDuration(double seconds) {
    if (!isfinite(seconds) || seconds <= 0) return @"";
    int total = (int)llround(seconds);
    int h = total / 3600;
    int m = (total % 3600) / 60;
    int s = total % 60;
    if (h > 0) return [NSString stringWithFormat:@"%d:%02d:%02d", h, m, s];
    return [NSString stringWithFormat:@"%02d:%02d", m, s];
}

static NSString *FormatBytes(long long bytes) {
    if (bytes <= 0) return @"0 B";
    return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

static NSString *FormatDate(double ts) {
    NSDate *d = [NSDate dateWithTimeIntervalSince1970:ts];
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    f.dateStyle = NSDateFormatterShortStyle;
    f.timeStyle = NSDateFormatterShortStyle;
    return [f stringFromDate:d];
}

static NSColor *AccentBlue(void) {
    return [NSColor controlAccentColor];
}

static NSImage *Symbol(NSString *name, NSString *desc) {
    if (@available(macOS 11.0, *)) {
        NSImage *img = [NSImage imageWithSystemSymbolName:name accessibilityDescription:desc];
        return img;
    }
    return nil;
}

static NSButton *MakeIconButton(NSString *title, NSString *symbolName, id target, SEL action, NSControlSize size) {
    NSButton *btn = [NSButton buttonWithTitle:title target:target action:action];
    btn.bezelStyle = NSBezelStyleRounded;
    btn.controlSize = size;
    NSImage *img = Symbol(symbolName, title);
    if (img) {
        btn.image = img;
        btn.imagePosition = title.length > 0 ? NSImageLeading : NSImageOnly;
        btn.imageHugsTitle = YES;
    }
    return btn;
}

static NSColor *TelegramBlue(void) {
    return AccentBlue();
}

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface CardView : NSView
@end
@implementation CardView
- (instancetype)init {
    self = [super init];
    if (self) {
        self.wantsLayer = YES;
        self.layer.cornerRadius = 12;
        self.layer.borderWidth = 1;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        [self updateAppearanceColors];
    }
    return self;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateAppearanceColors];
}
- (void)updateAppearanceColors {
    self.layer.backgroundColor = [NSColor controlBackgroundColor].CGColor;
    self.layer.borderColor = [[NSColor separatorColor] colorWithAlphaComponent:0.6].CGColor;
}
@end

@interface AutoNewlineURLTextView : NSTextView
@end

@implementation AutoNewlineURLTextView
- (void)paste:(id)sender {
    NSString *s = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
    if (!s) {
        [super paste:sender];
        return;
    }
    NSString *trimmed = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return;

    NSRange sel = self.selectedRange;
    NSString *existing = self.string ?: @"";
    BOOL needLeadingNewline = NO;
    if (sel.location > 0 && sel.location <= existing.length) {
        unichar prev = [existing characterAtIndex:(sel.location - 1)];
        if (prev != '\n' && prev != '\r') {
            needLeadingNewline = YES;
        }
    }
    NSString *toInsert = [NSString stringWithFormat:@"%@%@\n", needLeadingNewline ? @"\n" : @"", trimmed];
    [self insertText:toInsert replacementRange:sel];
}
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property (strong) NSWindow *window;
@property (strong) NSTask *worker;
@property (strong) NSFileHandle *stdinHandle;
@property (strong) NSMutableData *stdoutBuffer;
@property (copy) NSString *projectDir;

// State
@property BOOL configured;
@property BOOL authorized;
@property BOOL codeSent;
@property BOOL needsPassword;
@property (copy) NSString *apiId;
@property (copy) NSString *userName;
@property (copy) NSString *userHandle;
@property (copy) NSString *downloadDir;
@property (copy) NSString *filenameTemplate;
@property (copy) NSString *speedMode;
@property NSInteger maxConcurrent;
@property (strong) NSMutableArray<NSMutableDictionary *> *jobs;
@property (strong) NSArray<NSDictionary *> *files;
@property (strong) NSMutableDictionary<NSString *, NSImage *> *thumbCache;
@property (strong) NSMutableDictionary<NSString *, NSString *> *metaCache;
@property (strong) NSMutableSet<NSString *> *metaLoading;

// Menu bar
@property (strong) NSStatusItem *statusItem;

// Main UI
@property (strong) NSButton *statusButton;
@property (strong) NSTextView *urlsTextView;
@property (strong) NSTextField *downloadErrorLabel;
@property (strong) NSTextField *dirLabel;
@property (strong) NSPopUpButton *namingPopUp;
@property (strong) NSPopUpButton *speedPopUp;
@property (strong) NSPopUpButton *concurrentPopUp;
@property (strong) NSStackView *jobsStack;
@property (strong) NSStackView *filesStack;
@property (strong) NSButton *clearJobsButton;
@property (strong) NSButton *cancelAllButton;
@property (strong) NSButton *startQueueButton;
@property (strong) NSButton *exportBackupButton;
@property (strong) NSButton *deleteAllFilesButton;

// Batch Sheet
@property (strong) NSWindow *batchSheet;
@property (strong) NSTextField *batchUrlField;
@property (strong) NSSegmentedControl *batchModeSegment;
@property (strong) NSPopUpButton *batchCountPopUp;
@property (strong) NSView *batchLatestRow;
@property (strong) NSView *batchRangeRow;
@property (strong) NSTextField *batchStartIdField;
@property (strong) NSTextField *batchEndIdField;
@property (strong) NSTextField *batchFeedbackLabel;
@property (strong) NSButton *batchScanButton;

// Setup Sheet
@property (strong) NSWindow *setupSheet;
@property (strong) NSTextField *apiIdField;
@property (strong) NSTextField *apiHashField;
@property (strong) NSTextField *phoneField;
@property (strong) NSTextField *otpField;
@property (strong) NSSecureTextField *twoFaField;
@property (strong) NSTextField *setupFeedbackLabel;
@property (strong) NSView *phoneSection;
@property (strong) NSView *codeSection;
@property (strong) NSView *loggedOutSection;
@property (strong) NSView *loggedInSection;
@property (strong) NSTextField *loggedInUserLabel;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.stdoutBuffer = [NSMutableData data];
    self.jobs = [NSMutableArray array];
    self.files = @[];
    self.thumbCache = [NSMutableDictionary dictionary];
    self.metaCache = [NSMutableDictionary dictionary];
    self.metaLoading = [NSMutableSet set];
    self.apiId = @"";
    self.downloadDir = @"";
    self.filenameTemplate = @"code";
    self.speedMode = @"fast";
    self.maxConcurrent = 2;

    NSString *bundleParent = [[[NSBundle mainBundle] bundleURL] URLByDeletingLastPathComponent].path;
    if ([[NSFileManager defaultManager] fileExistsAtPath:[bundleParent stringByAppendingPathComponent:@"cli_worker.py"]]) {
        self.projectDir = bundleParent;
    } else {
        self.projectDir = @"/Users/haidangminh/TikaCrazy/telegram-downloader";
    }

    [self buildMainMenu];
    NSString *icnsPath = [[NSBundle mainBundle] pathForResource:@"AppIcon" ofType:@"icns"];
    if (icnsPath) {
        NSImage *appIcon = [[NSImage alloc] initWithContentsOfFile:icnsPath];
        if (appIcon) [NSApp setApplicationIconImage:appIcon];
    }
    [self buildStatusItem];
    [self buildMainWindow];
    [self startWorker];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return NO; // Keep running in Menu Bar; Cmd+Q or Menu Bar -> Thoát to exit
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    if (!flag) {
        [self showMainWindow:nil];
    }
    return YES;
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    if (sender == self.window) {
        [sender orderOut:nil];
        return NO;
    }
    return YES;
}

- (void)buildStatusItem {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    if (@available(macOS 11.0, *)) {
        NSImage *img = [NSImage imageWithSystemSymbolName:@"arrow.down.circle.fill" accessibilityDescription:@"Telegram Downloader"];
        img.template = YES;
        self.statusItem.button.image = img;
    } else {
        self.statusItem.button.title = @"⬇";
    }
    self.statusItem.button.toolTip = @"Telegram Video Downloader";

    NSMenu *menu = [[NSMenu alloc] init];
    [menu addItemWithTitle:@"Mở Telegram Video Downloader" action:@selector(showMainWindow:) keyEquivalent:@""];
    [menu addItemWithTitle:@"Dán & Tải nhanh từ Clipboard" action:@selector(quickPasteAndDownload:) keyEquivalent:@""];
    [menu addItemWithTitle:@"Mở thư mục lưu" action:@selector(openDownloadFolder:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:@"Cài đặt Telegram..." action:@selector(openSetupSheet:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:@"Thoát" action:@selector(terminate:) keyEquivalent:@"q"];
    self.statusItem.menu = menu;
}

- (void)showMainWindow:(id)sender {
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)quickPasteAndDownload:(id)sender {
    [self pasteClipboard:nil];
    [self showMainWindow:nil];
    [self startDownload:nil];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [self sendCommand:@{@"cmd": @"quit"}];
    if (self.worker && self.worker.isRunning) {
        [self.worker terminate];
    }
}

#pragma mark - Menu

- (void)buildMainMenu {
    NSMenu *menubar = [[NSMenu alloc] init];
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [menubar addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"Cài đặt Telegram..." action:@selector(openSetupSheet:) keyEquivalent:@","];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Thoát Telegram Video Downloader" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;

    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    [menubar addItem:editItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Sửa"];
    [editMenu addItemWithTitle:@"Hoàn tác" action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Cắt" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Sao chép" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Dán" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Chọn tất cả" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;

    NSApp.mainMenu = menubar;
}

#pragma mark - Main Window UI

- (void)buildMainWindow {
    NSRect frame = NSMakeRect(0, 0, 780, 640);
    NSUInteger style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    self.window = [[NSWindow alloc] initWithContentRect:frame styleMask:style backing:NSBackingStoreBuffered defer:NO];
    self.window.title = @"Telegram Video Downloader";
    self.window.minSize = NSMakeSize(660, 520);
    self.window.delegate = self;
    [self.window center];

    NSView *root = self.window.contentView;

    // Header
    NSView *header = [[NSView alloc] init];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:header];

    NSImageView *iconView = [[NSImageView alloc] init];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.image = [NSApp applicationIconImage];
    iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [header addSubview:iconView];

    NSTextField *title = [NSTextField labelWithString:@"Telegram Video Downloader"];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    [header addSubview:title];

    NSTextField *subtitle = [NSTextField labelWithString:@"Tải video từ kênh công khai, riêng tư & chặn lưu (native macOS)"];
    subtitle.translatesAutoresizingMaskIntoConstraints = NO;
    subtitle.font = [NSFont systemFontOfSize:12];
    subtitle.textColor = [NSColor secondaryLabelColor];
    [header addSubview:subtitle];

    self.statusButton = MakeIconButton(@"Đang kết nối...", @"circle.dotted", self, @selector(openSetupSheet:), NSControlSizeRegular);
    self.statusButton.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:self.statusButton];

    NSBox *sep = [[NSBox alloc] init];
    sep.boxType = NSBoxSeparator;
    sep.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:sep];

    // Scrollable Content
    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    [root addSubview:scroll];

    FlippedView *doc = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 740, 600)];
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.documentView = doc;

    NSStackView *mainStack = [[NSStackView alloc] init];
    mainStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    mainStack.alignment = NSLayoutAttributeLeading;
    mainStack.spacing = 14;
    mainStack.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:mainStack];

    // --- Input Card ---
    NSStackView *inputContent = [self makeCardInStack:mainStack title:@"Link video Telegram (mỗi dòng 1 link)" symbol:@"link"];

    NSScrollView *tvScroll = [[NSScrollView alloc] init];
    tvScroll.translatesAutoresizingMaskIntoConstraints = NO;
    tvScroll.hasVerticalScroller = YES;
    tvScroll.borderType = NSBezelBorder;
    self.urlsTextView = [[AutoNewlineURLTextView alloc] initWithFrame:NSMakeRect(0, 0, 680, 84)];
    self.urlsTextView.font = [NSFont monospacedSystemFontOfSize:12.5 weight:NSFontWeightRegular];
    self.urlsTextView.richText = NO;
    self.urlsTextView.automaticQuoteSubstitutionEnabled = NO;
    self.urlsTextView.automaticDashSubstitutionEnabled = NO;
    self.urlsTextView.autoresizingMask = NSViewWidthSizable;
    tvScroll.documentView = self.urlsTextView;
    [inputContent addArrangedSubview:tvScroll];
    [tvScroll.heightAnchor constraintEqualToConstant:88].active = YES;
    [tvScroll.widthAnchor constraintEqualToAnchor:inputContent.widthAnchor].active = YES;

    self.downloadErrorLabel = [NSTextField labelWithString:@""];
    self.downloadErrorLabel.textColor = [NSColor systemRedColor];
    self.downloadErrorLabel.font = [NSFont systemFontOfSize:12];
    self.downloadErrorLabel.hidden = YES;
    [inputContent addArrangedSubview:self.downloadErrorLabel];

    // Row 1: primary actions
    NSStackView *btnRow = [[NSStackView alloc] init];
    btnRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    btnRow.spacing = 8;

    NSButton *queueBtn = MakeIconButton(@"Thêm vào hàng chờ", @"plus.circle", self, @selector(enqueueOnly:), NSControlSizeRegular);
    queueBtn.keyEquivalent = @"\r";
    NSButton *dlBtn = MakeIconButton(@"Tải ngay", @"arrow.down.circle.fill", self, @selector(startDownload:), NSControlSizeRegular);
    if (@available(macOS 11.0, *)) {
        dlBtn.bezelColor = TelegramBlue();
    }
    NSButton *pasteBtn = MakeIconButton(@"Dán", @"doc.on.clipboard", self, @selector(pasteClipboard:), NSControlSizeRegular);
    NSButton *batchBtn = MakeIconButton(@"Hàng loạt...", @"square.stack.3d.down.right", self, @selector(openBatchSheet:), NSControlSizeRegular);

    NSView *spacer = [[NSView alloc] init];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *chooseDirBtn = MakeIconButton(@"Đổi thư mục", @"folder.badge.plus", self, @selector(chooseDownloadFolder:), NSControlSizeRegular);
    NSButton *folderBtn = MakeIconButton(@"Mở thư mục", @"folder", self, @selector(openDownloadFolder:), NSControlSizeRegular);

    [btnRow addArrangedSubview:queueBtn];
    [btnRow addArrangedSubview:dlBtn];
    [btnRow addArrangedSubview:batchBtn];
    [btnRow addArrangedSubview:pasteBtn];
    [btnRow addArrangedSubview:spacer];
    [btnRow addArrangedSubview:chooseDirBtn];
    [btnRow addArrangedSubview:folderBtn];
    [inputContent addArrangedSubview:btnRow];
    [btnRow.widthAnchor constraintEqualToAnchor:inputContent.widthAnchor].active = YES;

    // Row 2: options (naming + speed mode)
    NSStackView *optRow = [[NSStackView alloc] init];
    optRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    optRow.spacing = 10;

    NSTextField *nameLbl = [NSTextField labelWithString:@"Đặt tên:"];
    nameLbl.font = [NSFont systemFontOfSize:11.5];
    nameLbl.textColor = [NSColor secondaryLabelColor];
    self.namingPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.namingPopUp addItemsWithTitles:@[@"Kênh + mã ID", @"Kênh + ngày + ID"]];
    self.namingPopUp.target = self;
    self.namingPopUp.action = @selector(namingChanged:);
    self.namingPopUp.controlSize = NSControlSizeSmall;

    NSTextField *spdLbl = [NSTextField labelWithString:@"Tốc độ tải:"];
    spdLbl.font = [NSFont systemFontOfSize:11.5];
    spdLbl.textColor = [NSColor secondaryLabelColor];
    self.speedPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.speedPopUp addItemsWithTitles:@[@"Tiêu chuẩn (1 kết nối)", @"Nhanh (4 kết nối)", @"Tối đa (8 kết nối)"]];
    [self.speedPopUp selectItemAtIndex:1];
    self.speedPopUp.target = self;
    self.speedPopUp.action = @selector(speedChanged:);
    self.speedPopUp.controlSize = NSControlSizeSmall;

    NSTextField *concLbl = [NSTextField labelWithString:@"Đồng thời:"];
    concLbl.font = [NSFont systemFontOfSize:11.5];
    concLbl.textColor = [NSColor secondaryLabelColor];
    self.concurrentPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.concurrentPopUp addItemsWithTitles:@[@"1 video", @"2 video", @"3 video"]];
    [self.concurrentPopUp selectItemAtIndex:1];
    self.concurrentPopUp.target = self;
    self.concurrentPopUp.action = @selector(concurrentChanged:);
    self.concurrentPopUp.controlSize = NSControlSizeSmall;

    NSView *optSp = [[NSView alloc] init];
    [optSp setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [optRow addArrangedSubview:nameLbl];
    [optRow addArrangedSubview:self.namingPopUp];
    [optRow addArrangedSubview:spdLbl];
    [optRow addArrangedSubview:self.speedPopUp];
    [optRow addArrangedSubview:concLbl];
    [optRow addArrangedSubview:self.concurrentPopUp];
    [optRow addArrangedSubview:optSp];
    [inputContent addArrangedSubview:optRow];
    [optRow.widthAnchor constraintEqualToAnchor:inputContent.widthAnchor].active = YES;

    // --- Jobs Card ---
    NSStackView *jobsOuter = [self makeCardInStack:mainStack title:@"Hàng chờ & Tiến trình tải" symbol:@"tray.and.arrow.down"];

    NSStackView *jobsActionRow = [[NSStackView alloc] init];
    jobsActionRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    jobsActionRow.spacing = 8;

    self.startQueueButton = MakeIconButton(@"Bắt đầu tải hàng chờ", @"play.fill", self, @selector(startQueuedJobs:), NSControlSizeSmall);
    self.startQueueButton.hidden = YES;
    if (@available(macOS 11.0, *)) {
        self.startQueueButton.bezelColor = TelegramBlue();
    }
    [jobsActionRow addArrangedSubview:self.startQueueButton];

    self.cancelAllButton = MakeIconButton(@"Dừng tất cả", @"stop.fill", self, @selector(cancelAllJobs:), NSControlSizeSmall);
    self.cancelAllButton.hidden = YES;
    [jobsActionRow addArrangedSubview:self.cancelAllButton];

    self.exportBackupButton = MakeIconButton(@"Xuất backup link", @"square.and.arrow.down", self, @selector(exportLinksBackup:), NSControlSizeSmall);
    self.exportBackupButton.hidden = YES;
    [jobsActionRow addArrangedSubview:self.exportBackupButton];

    self.clearJobsButton = MakeIconButton(@"Xóa lịch sử xong", @"trash", self, @selector(clearFinishedJobs:), NSControlSizeSmall);
    self.clearJobsButton.hidden = YES;
    [jobsActionRow addArrangedSubview:self.clearJobsButton];

    [jobsOuter addArrangedSubview:jobsActionRow];

    self.jobsStack = [[NSStackView alloc] init];
    self.jobsStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.jobsStack.alignment = NSLayoutAttributeLeading;
    self.jobsStack.spacing = 8;
    self.jobsStack.translatesAutoresizingMaskIntoConstraints = NO;
    [jobsOuter addArrangedSubview:self.jobsStack];
    [self.jobsStack.widthAnchor constraintEqualToAnchor:jobsOuter.widthAnchor].active = YES;

    // --- Files Card ---
    NSStackView *filesOuter = [self makeCardInStack:mainStack title:@"Video đã tải" symbol:@"film"];

    NSStackView *filesMetaRow = [[NSStackView alloc] init];
    filesMetaRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    filesMetaRow.alignment = NSLayoutAttributeCenterY;
    filesMetaRow.spacing = 8;

    self.dirLabel = [NSTextField labelWithString:@""];
    self.dirLabel.font = [NSFont systemFontOfSize:11];
    self.dirLabel.textColor = [NSColor secondaryLabelColor];
    self.dirLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;

    NSView *filesSp = [[NSView alloc] init];
    [filesSp setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];

    self.deleteAllFilesButton = MakeIconButton(@"Xóa vĩnh viễn tất cả", @"trash.fill", self, @selector(deleteAllFilesAction:), NSControlSizeSmall);
    self.deleteAllFilesButton.hasDestructiveAction = YES;
    self.deleteAllFilesButton.hidden = YES;

    [filesMetaRow addArrangedSubview:self.dirLabel];
    [filesMetaRow addArrangedSubview:filesSp];
    [filesMetaRow addArrangedSubview:self.deleteAllFilesButton];
    [filesOuter addArrangedSubview:filesMetaRow];
    [filesMetaRow.widthAnchor constraintEqualToAnchor:filesOuter.widthAnchor].active = YES;

    self.filesStack = [[NSStackView alloc] init];
    self.filesStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.filesStack.alignment = NSLayoutAttributeLeading;
    self.filesStack.spacing = 6;
    self.filesStack.translatesAutoresizingMaskIntoConstraints = NO;
    [filesOuter addArrangedSubview:self.filesStack];
    [self.filesStack.widthAnchor constraintEqualToAnchor:filesOuter.widthAnchor].active = YES;

    // Layout constraints
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:root.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:68],

        [iconView.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [iconView.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [iconView.widthAnchor constraintEqualToConstant:40],
        [iconView.heightAnchor constraintEqualToConstant:40],

        [title.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:12],
        [title.topAnchor constraintEqualToAnchor:header.topAnchor constant:15],
        [subtitle.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [subtitle.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:2],

        [self.statusButton.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [self.statusButton.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],

        [sep.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [sep.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [sep.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],

        [scroll.topAnchor constraintEqualToAnchor:sep.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],

        [doc.topAnchor constraintEqualToAnchor:scroll.contentView.topAnchor],
        [doc.leadingAnchor constraintEqualToAnchor:scroll.contentView.leadingAnchor],
        [doc.trailingAnchor constraintEqualToAnchor:scroll.contentView.trailingAnchor],

        [mainStack.topAnchor constraintEqualToAnchor:doc.topAnchor constant:16],
        [mainStack.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor constant:16],
        [mainStack.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor constant:-16],
        [mainStack.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor constant:-20],
    ]];

    [self reloadJobsUI];
    [self reloadFilesUI];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (NSStackView *)makeCardInStack:(NSStackView *)parent title:(NSString *)title symbol:(NSString *)symbolName {
    CardView *card = [[CardView alloc] init];
    NSStackView *inner = [[NSStackView alloc] init];
    inner.orientation = NSUserInterfaceLayoutOrientationVertical;
    inner.alignment = NSLayoutAttributeLeading;
    inner.spacing = 10;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];

    NSStackView *hdrRow = [[NSStackView alloc] init];
    hdrRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    hdrRow.alignment = NSLayoutAttributeCenterY;
    hdrRow.spacing = 6;
    NSImage *icon = Symbol(symbolName, title);
    if (icon) {
        NSImageView *iv = [[NSImageView alloc] init];
        iv.image = icon;
        iv.contentTintColor = TelegramBlue();
        iv.translatesAutoresizingMaskIntoConstraints = NO;
        [iv.widthAnchor constraintEqualToConstant:15].active = YES;
        [iv.heightAnchor constraintEqualToConstant:15].active = YES;
        [hdrRow addArrangedSubview:iv];
    }
    NSTextField *titleLabel = [NSTextField labelWithString:title];
    titleLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    [hdrRow addArrangedSubview:titleLabel];
    [inner addArrangedSubview:hdrRow];

    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];

    [parent addArrangedSubview:card];
    [card.widthAnchor constraintEqualToAnchor:parent.widthAnchor].active = YES;
    return inner;
}

#pragma mark - Worker Process (stdin/stdout JSON lines)

- (void)startWorker {
    NSString *pythonPath = [self.projectDir stringByAppendingPathComponent:@".venv/bin/python"];
    NSString *workerPath = [self.projectDir stringByAppendingPathComponent:@"cli_worker.py"];
    NSFileManager *fm = [NSFileManager defaultManager];

    if (![fm fileExistsAtPath:pythonPath] || ![fm fileExistsAtPath:workerPath]) {
        [self showDownloadError:[NSString stringWithFormat:@"Không tìm thấy Python venv hoặc cli_worker.py tại %@", self.projectDir]];
        return;
    }

    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:pythonPath];
    task.arguments = @[workerPath];
    task.currentDirectoryURL = [NSURL fileURLWithPath:self.projectDir];

    NSMutableDictionary *env = [NSProcessInfo processInfo].environment.mutableCopy;
    env[@"PYTHONUNBUFFERED"] = @"1";
    task.environment = env;

    NSPipe *inPipe = [NSPipe pipe];
    NSPipe *outPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    task.standardInput = inPipe;
    task.standardOutput = outPipe;
    task.standardError = errPipe;

    __weak typeof(self) weakSelf = self;
    outPipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *handle) {
        NSData *data = handle.availableData;
        if (data.length == 0) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf consumeWorkerData:data];
        });
    };
    errPipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *handle) {
        (void)handle.availableData;
    };

    NSError *err = nil;
    if (![task launchAndReturnError:&err]) {
        [self showDownloadError:[NSString stringWithFormat:@"Không khởi động được worker: %@", err.localizedDescription]];
        return;
    }
    self.worker = task;
    self.stdinHandle = inPipe.fileHandleForWriting;
}

- (void)sendCommand:(NSDictionary *)cmd {
    if (!self.stdinHandle) return;
    NSData *json = [NSJSONSerialization dataWithJSONObject:cmd options:0 error:nil];
    if (!json) return;
    NSMutableData *line = [json mutableCopy];
    [line appendBytes:"\n" length:1];
    @try {
        [self.stdinHandle writeData:line];
    } @catch (NSException *e) {
    }
}

- (void)consumeWorkerData:(NSData *)data {
    [self.stdoutBuffer appendData:data];
    const uint8_t newline = '\n';
    while (YES) {
        NSRange range = [self.stdoutBuffer rangeOfData:[NSData dataWithBytes:&newline length:1]
                                               options:0
                                                 range:NSMakeRange(0, self.stdoutBuffer.length)];
        if (range.location == NSNotFound) break;
        NSData *line = [self.stdoutBuffer subdataWithRange:NSMakeRange(0, range.location)];
        [self.stdoutBuffer replaceBytesInRange:NSMakeRange(0, range.location + 1) withBytes:NULL length:0];
        if (line.length == 0) continue;
        NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:line options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) {
            [self handleWorkerEvent:obj];
        }
    }
}

- (void)handleWorkerEvent:(NSDictionary *)obj {
    NSString *type = obj[@"type"];
    if ([type isEqualToString:@"status"]) {
        BOOL firstLoad = (self.downloadDir.length == 0);
        self.configured = [obj[@"configured"] boolValue];
        self.authorized = [obj[@"authorized"] boolValue];
        NSString *aid = obj[@"api_id"];
        if ([aid isKindOfClass:[NSString class]] && aid.length > 0 && self.apiId.length == 0) {
            self.apiId = aid;
        }
        NSString *dir = obj[@"download_dir"];
        if ([dir isKindOfClass:[NSString class]]) {
            self.downloadDir = dir;
            self.dirLabel.stringValue = dir;
        }
        NSString *tmpl = obj[@"filename_template"];
        if ([tmpl isKindOfClass:[NSString class]] && tmpl.length > 0) {
            self.filenameTemplate = tmpl;
            if (self.namingPopUp) {
                NSInteger tIdx = [tmpl isEqualToString:@"smart"] ? 1 : 0;
                [self.namingPopUp selectItemAtIndex:tIdx];
            }
        }
        NSDictionary *u = obj[@"user"];
        if ([u isKindOfClass:[NSDictionary class]]) {
            self.userName = u[@"name"] ?: @"";
            self.userHandle = u[@"username"] ?: @"";
        } else {
            self.userName = @"";
            self.userHandle = @"";
        }
        NSString *spd = obj[@"speed_mode"];
        if ([spd isKindOfClass:[NSString class]] && spd.length > 0) {
            self.speedMode = spd;
            if (self.speedPopUp) {
                NSInteger idx = [spd isEqualToString:@"standard"] ? 0 : ([spd isEqualToString:@"max"] ? 2 : 1);
                [self.speedPopUp selectItemAtIndex:idx];
            }
        }
        NSNumber *mc = obj[@"max_concurrent"];
        if ([mc isKindOfClass:[NSNumber class]]) {
            NSInteger n = MAX(1, MIN(mc.integerValue, 3));
            self.maxConcurrent = n;
            if (self.concurrentPopUp) {
                [self.concurrentPopUp selectItemAtIndex:(n - 1)];
            }
        }
        if (self.authorized) {
            self.codeSent = NO;
            self.needsPassword = NO;
            NSString *label = self.userHandle.length > 0 ? [NSString stringWithFormat:@"@%@", self.userHandle] : self.userName;
            self.statusButton.title = label;
            self.statusButton.image = Symbol(@"checkmark.circle.fill", @"Đã kết nối");
            self.statusButton.contentTintColor = [NSColor systemGreenColor];
        } else {
            self.statusButton.title = self.configured ? @"Chưa đăng nhập" : @"Cài đặt Telegram";
            self.statusButton.image = Symbol(@"exclamationmark.circle.fill", @"Chưa đăng nhập");
            self.statusButton.contentTintColor = [NSColor systemOrangeColor];
        }
        [self refreshSetupSheetState];
        if (firstLoad && !self.authorized) {
            [self openSetupSheet:nil];
        }
    } else if ([type isEqualToString:@"code_sent"]) {
        self.codeSent = YES;
        self.needsPassword = NO;
        if (self.otpField) self.otpField.enabled = YES;
        [self setSetupFeedback:@"Đã gửi mã OTP! Kiểm tra tin nhắn trong app Telegram." isError:NO];
        [self refreshSetupSheetState];
    } else if ([type isEqualToString:@"needs_password"]) {
        self.needsPassword = YES;
        [self setSetupFeedback:(obj[@"message"] ?: @"Cần nhập mật khẩu 2FA.") isError:NO];
        [self refreshSetupSheetState];
        if (self.otpField) self.otpField.enabled = NO;
        if (self.twoFaField) [self.setupSheet makeFirstResponder:self.twoFaField];
    } else if ([type isEqualToString:@"auth_ok"]) {
        [self setSetupFeedback:@"Đăng nhập Telegram thành công!" isError:NO];
    } else if ([type isEqualToString:@"error"]) {
        NSString *msg = obj[@"message"] ?: @"Có lỗi xảy ra.";
        if (self.setupSheet && self.window.attachedSheet == self.setupSheet) {
            [self setSetupFeedback:msg isError:YES];
        } else if (self.batchSheet && self.window.attachedSheet == self.batchSheet) {
            self.batchScanButton.enabled = YES;
            self.batchFeedbackLabel.stringValue = msg;
            self.batchFeedbackLabel.textColor = [NSColor systemRedColor];
            self.batchFeedbackLabel.hidden = NO;
        } else {
            [self showDownloadError:msg];
        }
    } else if ([type isEqualToString:@"batch_found"]) {
        if (self.batchScanButton) self.batchScanButton.enabled = YES;
        NSArray *urls = obj[@"urls"];
        NSInteger skipped = [obj[@"skipped"] integerValue];
        NSString *src = obj[@"source"] ?: @"kênh";
        NSInteger added = 0;
        if ([urls isKindOfClass:[NSArray class]]) {
            NSMutableSet *existingUrls = [NSMutableSet set];
            for (NSDictionary *j in self.jobs) {
                NSString *u = j[@"url"];
                if (u.length > 0) [existingUrls addObject:u];
            }
            for (NSString *u in urls) {
                if (![u isKindOfClass:[NSString class]] || u.length == 0) continue;
                if ([existingUrls containsObject:u]) {
                    skipped++;
                    continue;
                }
                [existingUrls addObject:u];
                NSString *jid = [[[NSUUID UUID] UUIDString] substringToIndex:8];
                [self.jobs insertObject:[@{
                    @"id": jid, @"url": u, @"status": @"queued",
                    @"message": @"Trong hàng chờ (quét hàng loạt)",
                    @"progress": @0, @"downloaded": @0, @"total": @0, @"speed_bps": @0
                } mutableCopy] atIndex:0];
                added++;
            }
        }
        [self persistJobs];
        [self reloadJobsUI];
        if (self.batchFeedbackLabel) {
            self.batchFeedbackLabel.stringValue = [NSString stringWithFormat:@"%@: đã thêm %ld video vào hàng chờ (bỏ qua %ld trùng/đã tải).", src, (long)added, (long)skipped];
            self.batchFeedbackLabel.textColor = [NSColor systemGreenColor];
            self.batchFeedbackLabel.hidden = NO;
        }
    } else if ([type isEqualToString:@"job"]) {
        NSString *jid = obj[@"id"];
        if (!jid) return;
        NSMutableDictionary *existing = nil;
        for (NSMutableDictionary *j in self.jobs) {
            if ([j[@"id"] isEqualToString:jid]) { existing = j; break; }
        }
        if (!existing) {
            existing = [NSMutableDictionary dictionaryWithObject:jid forKey:@"id"];
            [self.jobs insertObject:existing atIndex:0];
        }
        existing[@"url"] = obj[@"url"] ?: @"";
        existing[@"status"] = obj[@"status"] ?: @"queued";
        existing[@"message"] = obj[@"message"] ?: @"";
        existing[@"progress"] = obj[@"progress"] ?: @0;
        existing[@"downloaded"] = obj[@"downloaded"] ?: @0;
        existing[@"total"] = obj[@"total"] ?: @0;
        existing[@"speed_bps"] = obj[@"speed_bps"] ?: @0;
        NSString *st = existing[@"status"];
        if ([st isEqualToString:@"done"] || [st isEqualToString:@"error"] || [st isEqualToString:@"cancelled"]) {
            [self persistJobs];
        }
        [self reloadJobsUI];
    } else if ([type isEqualToString:@"history"]) {
        NSArray *list = obj[@"jobs"];
        if ([list isKindOfClass:[NSArray class]] && self.jobs.count == 0) {
            for (NSDictionary *item in list) {
                if ([item isKindOfClass:[NSDictionary class]]) {
                    [self.jobs addObject:[item mutableCopy]];
                }
            }
            [self reloadJobsUI];
        }
    } else if ([type isEqualToString:@"files"]) {
        NSString *dir = obj[@"download_dir"];
        if ([dir isKindOfClass:[NSString class]]) {
            self.downloadDir = dir;
            self.dirLabel.stringValue = dir;
        }
        NSString *tmpl = obj[@"filename_template"];
        if ([tmpl isKindOfClass:[NSString class]] && tmpl.length > 0) {
            self.filenameTemplate = tmpl;
            if (self.namingPopUp) {
                NSInteger tIdx = [tmpl isEqualToString:@"smart"] ? 1 : 0;
                [self.namingPopUp selectItemAtIndex:tIdx];
            }
        }
        NSArray *list = obj[@"files"];
        if ([list isKindOfClass:[NSArray class]]) {
            self.files = list;
            [self reloadFilesUI];
        }
    }
}

#pragma mark - Dynamic Lists

- (void)reloadJobsUI {
    for (NSView *v in self.jobsStack.arrangedSubviews.copy) {
        [self.jobsStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    BOOL hasActive = NO;
    NSInteger queuedCount = 0;
    for (NSDictionary *j in self.jobs) {
        NSString *s = j[@"status"];
        if ([s isEqualToString:@"waiting"] || [s isEqualToString:@"fetching"] || [s isEqualToString:@"downloading"]) {
            hasActive = YES;
        } else if ([s isEqualToString:@"queued"]) {
            queuedCount++;
        }
    }
    self.startQueueButton.hidden = (queuedCount == 0);
    if (queuedCount > 0) {
        self.startQueueButton.title = [NSString stringWithFormat:@"Bắt đầu tải hàng chờ (%ld)", (long)queuedCount];
    }
    self.cancelAllButton.hidden = !hasActive;
    self.exportBackupButton.hidden = (self.jobs.count == 0);
    self.clearJobsButton.hidden = (self.jobs.count == 0);
    if (self.jobs.count == 0) {
        NSTextField *empty = [NSTextField labelWithString:@"Chưa có tác vụ tải nào."];
        empty.textColor = [NSColor secondaryLabelColor];
        empty.font = [NSFont systemFontOfSize:12];
        [self.jobsStack addArrangedSubview:empty];
        return;
    }
    for (NSUInteger i = 0; i < self.jobs.count; i++) {
        NSDictionary *job = self.jobs[i];
        NSStackView *row = [[NSStackView alloc] init];
        row.orientation = NSUserInterfaceLayoutOrientationVertical;
        row.alignment = NSLayoutAttributeLeading;
        row.spacing = 4;
        row.translatesAutoresizingMaskIntoConstraints = NO;

        NSString *status = job[@"status"];
        BOOL isQueued = [status isEqualToString:@"queued"];
        BOOL isWaiting = [status isEqualToString:@"waiting"];
        BOOL isActive = isWaiting || [status isEqualToString:@"fetching"] || [status isEqualToString:@"downloading"];
        double pct = [job[@"progress"] doubleValue];
        long long dl = [job[@"downloaded"] longLongValue];
        long long tot = [job[@"total"] longLongValue];
        double speed = [job[@"speed_bps"] doubleValue];

        NSTextField *msgLabel = [NSTextField labelWithString:job[@"message"] ?: @""];
        msgLabel.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
        msgLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        if ([status isEqualToString:@"done"]) msgLabel.textColor = [NSColor systemGreenColor];
        else if ([status isEqualToString:@"error"]) msgLabel.textColor = [NSColor systemRedColor];
        else if ([status isEqualToString:@"cancelled"]) msgLabel.textColor = [NSColor systemOrangeColor];
        else if (isQueued) msgLabel.textColor = [NSColor secondaryLabelColor];

        NSString *badge;
        NSColor *badgeColor;
        if ([status isEqualToString:@"done"]) {
            badge = @"Xong";
            badgeColor = [NSColor systemGreenColor];
        } else if ([status isEqualToString:@"error"]) {
            badge = @"Lỗi";
            badgeColor = [NSColor systemRedColor];
        } else if ([status isEqualToString:@"cancelled"]) {
            badge = @"Đã dừng";
            badgeColor = [NSColor systemOrangeColor];
        } else if (isQueued) {
            badge = @"Hàng chờ";
            badgeColor = [NSColor secondaryLabelColor];
        } else if (isWaiting) {
            badge = @"Chờ lượt";
            badgeColor = [NSColor secondaryLabelColor];
        } else {
            badge = [NSString stringWithFormat:@"%d%%", (int)llround(pct)];
            badgeColor = TelegramBlue();
        }
        NSTextField *pctLabel = [NSTextField labelWithString:badge];
        pctLabel.font = [NSFont monospacedDigitSystemFontOfSize:11.5 weight:NSFontWeightSemibold];
        pctLabel.textColor = badgeColor;

        NSStackView *top = [[NSStackView alloc] init];
        top.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        top.spacing = 8;
        NSView *sp = [[NSView alloc] init];
        [sp setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [top addArrangedSubview:msgLabel];
        [top addArrangedSubview:sp];
        [top addArrangedSubview:pctLabel];
        if (isQueued) {
            NSButton *startOneBtn = MakeIconButton(@"Tải", @"play.fill", self, @selector(retryJobAction:), NSControlSizeSmall);
            startOneBtn.tag = (NSInteger)i;
            NSButton *removeBtn = MakeIconButton(@"Xóa", @"xmark", self, @selector(removeQueuedJobAction:), NSControlSizeSmall);
            removeBtn.tag = (NSInteger)i;
            [top addArrangedSubview:startOneBtn];
            [top addArrangedSubview:removeBtn];
        } else if (isActive) {
            NSButton *stopBtn = MakeIconButton(@"Dừng", @"stop.fill", self, @selector(cancelJobAction:), NSControlSizeSmall);
            stopBtn.tag = (NSInteger)i;
            [top addArrangedSubview:stopBtn];
        } else if ([status isEqualToString:@"error"] || [status isEqualToString:@"cancelled"]) {
            NSButton *retryBtn = MakeIconButton(@"Thử lại", @"arrow.clockwise", self, @selector(retryJobAction:), NSControlSizeSmall);
            retryBtn.tag = (NSInteger)i;
            [top addArrangedSubview:retryBtn];
        }
        [row addArrangedSubview:top];
        [top.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;

        NSMutableArray *details = [NSMutableArray arrayWithObject:(job[@"url"] ?: @"")];
        if (tot > 0) [details addObject:[NSString stringWithFormat:@"%@ / %@", FormatBytes(dl), FormatBytes(tot)]];
        if (speed > 0) [details addObject:[NSString stringWithFormat:@"%@/s", FormatBytes((long long)speed)]];
        NSTextField *sub = [NSTextField labelWithString:[details componentsJoinedByString:@" • "]];
        sub.font = [NSFont systemFontOfSize:11];
        sub.textColor = [NSColor secondaryLabelColor];
        sub.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [row addArrangedSubview:sub];

        NSProgressIndicator *bar = [[NSProgressIndicator alloc] init];
        bar.indeterminate = NO;
        bar.minValue = 0;
        bar.maxValue = 100;
        bar.doubleValue = pct;
        bar.style = NSProgressIndicatorStyleBar;
        bar.controlSize = NSControlSizeSmall;
        bar.translatesAutoresizingMaskIntoConstraints = NO;
        [row addArrangedSubview:bar];
        [bar.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;

        [self.jobsStack addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:self.jobsStack.widthAnchor].active = YES;
    }
}

- (void)reloadFilesUI {
    for (NSView *v in self.filesStack.arrangedSubviews.copy) {
        [self.filesStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    self.deleteAllFilesButton.hidden = (self.files.count == 0);
    if (self.files.count > 0) {
        self.deleteAllFilesButton.title = [NSString stringWithFormat:@"Xóa vĩnh viễn tất cả (%lu)", (unsigned long)self.files.count];
    }
    if (self.files.count == 0) {
        NSTextField *empty = [NSTextField labelWithString:@"Chưa có video nào trong thư mục tải."];
        empty.textColor = [NSColor secondaryLabelColor];
        empty.font = [NSFont systemFontOfSize:12];
        [self.filesStack addArrangedSubview:empty];
        return;
    }
    for (NSUInteger i = 0; i < self.files.count; i++) {
        NSDictionary *f = self.files[i];
        NSString *filePath = f[@"path"] ?: @"";
        NSStackView *row = [[NSStackView alloc] init];
        row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        row.alignment = NSLayoutAttributeCenterY;
        row.spacing = 10;
        row.translatesAutoresizingMaskIntoConstraints = NO;

        // Thumbnail preview
        NSImageView *thumb = [[NSImageView alloc] init];
        thumb.translatesAutoresizingMaskIntoConstraints = NO;
        thumb.imageScaling = NSImageScaleProportionallyUpOrDown;
        thumb.wantsLayer = YES;
        thumb.layer.cornerRadius = 6;
        thumb.layer.masksToBounds = YES;
        thumb.layer.backgroundColor = [[NSColor quaternaryLabelColor] colorWithAlphaComponent:0.25].CGColor;
        NSImage *cachedImg = self.thumbCache[filePath];
        if (cachedImg) {
            thumb.image = cachedImg;
        } else if (@available(macOS 11.0, *)) {
            thumb.image = [NSImage imageWithSystemSymbolName:@"film" accessibilityDescription:@"Video"];
        }
        [thumb.widthAnchor constraintEqualToConstant:64].active = YES;
        [thumb.heightAnchor constraintEqualToConstant:40].active = YES;

        NSStackView *info = [[NSStackView alloc] init];
        info.orientation = NSUserInterfaceLayoutOrientationVertical;
        info.alignment = NSLayoutAttributeLeading;
        info.spacing = 2;
        NSTextField *name = [NSTextField labelWithString:f[@"name"] ?: @""];
        name.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
        name.lineBreakMode = NSLineBreakByTruncatingMiddle;
        NSString *extraMeta = self.metaCache[filePath];
        NSString *metaStr = extraMeta.length > 0
            ? [NSString stringWithFormat:@"%@ • %@ • %@", extraMeta, FormatBytes([f[@"size"] longLongValue]), FormatDate([f[@"modified"] doubleValue])]
            : [NSString stringWithFormat:@"%@ • %@", FormatBytes([f[@"size"] longLongValue]), FormatDate([f[@"modified"] doubleValue])];
        NSTextField *meta = [NSTextField labelWithString:metaStr];
        meta.font = [NSFont systemFontOfSize:11];
        meta.textColor = [NSColor secondaryLabelColor];
        [info addArrangedSubview:name];
        [info addArrangedSubview:meta];

        if (!cachedImg && filePath.length > 0 && ![self.metaLoading containsObject:filePath]) {
            [self loadVideoMetadataAndThumbnail:filePath];
        }

        NSView *sp = [[NSView alloc] init];
        [sp setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];

        NSButton *airdropBtn = MakeIconButton(@"AirDrop", @"square.and.arrow.up", self, @selector(airdropFileAction:), NSControlSizeSmall);
        airdropBtn.tag = (NSInteger)i;
        if (@available(macOS 11.0, *)) {
            airdropBtn.bezelColor = TelegramBlue();
        }
        NSButton *openBtn = MakeIconButton(@"Xem", @"play.fill", self, @selector(openFileAction:), NSControlSizeSmall);
        openBtn.tag = (NSInteger)i;
        NSButton *finderBtn = MakeIconButton(@"Finder", @"folder", self, @selector(revealFileAction:), NSControlSizeSmall);
        finderBtn.tag = (NSInteger)i;
        NSButton *delBtn = MakeIconButton(@"Xóa vĩnh viễn", @"trash", self, @selector(deleteFileAction:), NSControlSizeSmall);
        delBtn.tag = (NSInteger)i;
        delBtn.hasDestructiveAction = YES;

        [row addArrangedSubview:thumb];
        [row addArrangedSubview:info];
        [row addArrangedSubview:sp];
        [row addArrangedSubview:airdropBtn];
        [row addArrangedSubview:openBtn];
        [row addArrangedSubview:finderBtn];
        [row addArrangedSubview:delBtn];

        [self.filesStack addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:self.filesStack.widthAnchor].active = YES;
    }
}

- (void)loadVideoMetadataAndThumbnail:(NSString *)filePath {
    [self.metaLoading addObject:filePath];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURL *url = [NSURL fileURLWithPath:filePath];
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];

        double durSec = CMTimeGetSeconds(asset.duration);
        NSMutableArray *parts = [NSMutableArray array];
        NSString *durStr = FormatDuration(durSec);
        if (durStr.length > 0) [parts addObject:durStr];

        NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
        if (tracks.count > 0) {
            AVAssetTrack *t = tracks.firstObject;
            CGSize natural = CGSizeApplyAffineTransform(t.naturalSize, t.preferredTransform);
            int w = (int)llround(fabs(natural.width));
            int h = (int)llround(fabs(natural.height));
            if (w > 0 && h > 0) {
                [parts addObject:[NSString stringWithFormat:@"%dx%d", w, h]];
            }
        }
        NSString *metaText = [parts componentsJoinedByString:@" • "];

        AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        gen.appliesPreferredTrackTransform = YES;
        gen.maximumSize = CGSizeMake(160, 100);
        CMTime time = CMTimeMakeWithSeconds((isfinite(durSec) && durSec > 1.0) ? 1.0 : 0.0, 600);
        NSError *err = nil;
        CGImageRef cgImg = [gen copyCGImageAtTime:time actualTime:NULL error:&err];
        NSImage *img = nil;
        if (cgImg) {
            img = [[NSImage alloc] initWithCGImage:cgImg size:NSMakeSize(64, 40)];
            CGImageRelease(cgImg);
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (img) self.thumbCache[filePath] = img;
            if (metaText.length > 0) self.metaCache[filePath] = metaText;
            [self.metaLoading removeObject:filePath];
            [self reloadFilesUI];
        });
    });
}

#pragma mark - Actions

- (void)showDownloadError:(NSString *)msg {
    self.downloadErrorLabel.stringValue = msg;
    self.downloadErrorLabel.hidden = NO;
}

- (void)pasteClipboard:(id)sender {
    NSString *s = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (s.length == 0) return;
    NSString *cur = [self.urlsTextView.string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.urlsTextView.string = cur.length == 0 ? [s stringByAppendingString:@"\n"] : [NSString stringWithFormat:@"%@\n%@\n", cur, s];
    [self.urlsTextView setSelectedRange:NSMakeRange(self.urlsTextView.string.length, 0)];
}

- (void)persistJobs {
    [self sendCommand:@{@"cmd": @"save_jobs", @"jobs": self.jobs}];
}

- (void)speedChanged:(NSPopUpButton *)sender {
    NSInteger idx = sender.indexOfSelectedItem;
    NSString *mode = (idx == 0) ? @"standard" : ((idx == 2) ? @"max" : @"fast");
    self.speedMode = mode;
    [self sendCommand:@{@"cmd": @"set_speed_mode", @"mode": mode}];
}

- (void)concurrentChanged:(NSPopUpButton *)sender {
    NSInteger n = sender.indexOfSelectedItem + 1;
    self.maxConcurrent = MAX(1, MIN(n, 3));
    [self sendCommand:@{@"cmd": @"set_max_concurrent", @"count": @(self.maxConcurrent)}];
}

#pragma mark - Batch Scan Sheet

- (void)openBatchSheet:(id)sender {
    if (!self.authorized) {
        [self openSetupSheet:nil];
        return;
    }
    if (!self.batchSheet) {
        [self buildBatchSheet];
    }
    self.batchFeedbackLabel.hidden = YES;
    self.batchScanButton.enabled = YES;
    if (self.window.attachedSheet == nil) {
        [self.window beginSheet:self.batchSheet completionHandler:nil];
    }
}

- (void)closeBatchSheet:(id)sender {
    if (self.batchSheet) {
        [self.window endSheet:self.batchSheet];
    }
}

- (void)batchModeChanged:(NSSegmentedControl *)sender {
    BOOL isRange = (sender.selectedSegment == 1);
    self.batchLatestRow.hidden = isRange;
    self.batchRangeRow.hidden = !isRange;
}

- (void)startBatchScan:(id)sender {
    NSString *url = [self.batchUrlField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (url.length == 0) {
        self.batchFeedbackLabel.stringValue = @"Vui lòng nhập link kênh hoặc tin nhắn Telegram.";
        self.batchFeedbackLabel.textColor = [NSColor systemRedColor];
        self.batchFeedbackLabel.hidden = NO;
        return;
    }
    BOOL isRange = (self.batchModeSegment.selectedSegment == 1);
    self.batchScanButton.enabled = NO;
    self.batchFeedbackLabel.stringValue = @"Đang quét danh sách video từ Telegram...";
    self.batchFeedbackLabel.textColor = [NSColor secondaryLabelColor];
    self.batchFeedbackLabel.hidden = NO;

    if (isRange) {
        NSInteger sId = self.batchStartIdField.integerValue;
        NSInteger eId = self.batchEndIdField.integerValue;
        [self sendCommand:@{
            @"cmd": @"scan_batch",
            @"url": url,
            @"mode": @"range",
            @"start_id": @(sId),
            @"end_id": @(eId),
        }];
    } else {
        NSInteger sel = self.batchCountPopUp.indexOfSelectedItem;
        NSInteger count = (sel == 0) ? 10 : ((sel == 1) ? 20 : ((sel == 2) ? 50 : 0));
        [self sendCommand:@{
            @"cmd": @"scan_batch",
            @"url": url,
            @"mode": @"latest",
            @"count": @(count),
        }];
    }
}

- (void)buildBatchSheet {
    self.batchSheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 320)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    NSView *cv = self.batchSheet.contentView;
    NSStackView *stack = [[NSStackView alloc] init];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [cv addSubview:stack];

    NSTextField *hdr = [NSTextField labelWithString:@"Tải hàng loạt theo kênh / khoảng tin nhắn"];
    hdr.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    [stack addArrangedSubview:hdr];

    NSTextField *hint = [NSTextField wrappingLabelWithString:@"Dán link kênh hoặc 1 tin nhắn bất kỳ (ví dụ https://t.me/channel_name hoặc https://t.me/c/123456/100). Video trùng hoặc đã tải sẽ tự động bỏ qua."];
    hint.font = [NSFont systemFontOfSize:11.5];
    hint.textColor = [NSColor secondaryLabelColor];
    [stack addArrangedSubview:hint];

    self.batchUrlField = [[NSTextField alloc] init];
    self.batchUrlField.placeholderString = @"https://t.me/channel_name/100";
    self.batchUrlField.translatesAutoresizingMaskIntoConstraints = NO;
    [stack addArrangedSubview:self.batchUrlField];
    [self.batchUrlField.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    [self.batchUrlField.heightAnchor constraintEqualToConstant:26].active = YES;

    self.batchModeSegment = [NSSegmentedControl segmentedControlWithLabels:@[@"Video mới nhất", @"Theo khoảng ID"]
                                                              trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                    target:self
                                                                    action:@selector(batchModeChanged:)];
    self.batchModeSegment.selectedSegment = 0;
    [stack addArrangedSubview:self.batchModeSegment];

    // Latest row
    NSStackView *latestRow = [[NSStackView alloc] init];
    latestRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    latestRow.spacing = 8;
    [latestRow addArrangedSubview:[NSTextField labelWithString:@"Số lượng:"]];
    self.batchCountPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.batchCountPopUp addItemsWithTitles:@[@"10 video mới nhất", @"20 video mới nhất", @"50 video mới nhất", @"Tất cả gần đây (tối đa 200)"]];
    [latestRow addArrangedSubview:self.batchCountPopUp];
    self.batchLatestRow = latestRow;
    [stack addArrangedSubview:latestRow];

    // Range row
    NSStackView *rangeRow = [[NSStackView alloc] init];
    rangeRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    rangeRow.spacing = 8;
    [rangeRow addArrangedSubview:[NSTextField labelWithString:@"Từ ID:"]];
    self.batchStartIdField = [[NSTextField alloc] init];
    self.batchStartIdField.placeholderString = @"100";
    [self.batchStartIdField.widthAnchor constraintEqualToConstant:100].active = YES;
    [rangeRow addArrangedSubview:self.batchStartIdField];
    [rangeRow addArrangedSubview:[NSTextField labelWithString:@"Đến ID:"]];
    self.batchEndIdField = [[NSTextField alloc] init];
    self.batchEndIdField.placeholderString = @"150";
    [self.batchEndIdField.widthAnchor constraintEqualToConstant:100].active = YES;
    [rangeRow addArrangedSubview:self.batchEndIdField];
    rangeRow.hidden = YES;
    self.batchRangeRow = rangeRow;
    [stack addArrangedSubview:rangeRow];

    self.batchFeedbackLabel = [NSTextField wrappingLabelWithString:@""];
    self.batchFeedbackLabel.font = [NSFont systemFontOfSize:12];
    self.batchFeedbackLabel.hidden = YES;
    [stack addArrangedSubview:self.batchFeedbackLabel];

    NSStackView *footer = [[NSStackView alloc] init];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.spacing = 8;
    self.batchScanButton = MakeIconButton(@"Quét & thêm vào hàng chờ", @"magnifyingglass", self, @selector(startBatchScan:), NSControlSizeRegular);
    if (@available(macOS 11.0, *)) {
        self.batchScanButton.bezelColor = TelegramBlue();
    }
    NSView *fSp = [[NSView alloc] init];
    [fSp setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *closeBtn = [NSButton buttonWithTitle:@"Đóng" target:self action:@selector(closeBatchSheet:)];
    closeBtn.keyEquivalent = @"\033";
    [footer addArrangedSubview:self.batchScanButton];
    [footer addArrangedSubview:fSp];
    [footer addArrangedSubview:closeBtn];
    [stack addArrangedSubview:footer];
    [footer.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:cv.topAnchor constant:18],
        [stack.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-20],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:cv.bottomAnchor constant:-16],
    ]];
}

- (void)exportLinksBackup:(id)sender {
    NSMutableArray *urls = [NSMutableArray array];
    for (NSDictionary *j in self.jobs) {
        NSString *u = j[@"url"];
        if (u.length > 0) [urls addObject:u];
    }
    if (urls.count == 0) return;

    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.nameFieldStringValue = @"telegram_links_backup.txt";
    panel.title = @"Xuất backup danh sách link";
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && panel.URL) {
            NSString *content = [urls componentsJoinedByString:@"\n"];
            [content writeToURL:panel.URL atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
    }];
}

- (void)enqueueOnly:(id)sender {
    self.downloadErrorLabel.hidden = YES;
    NSArray *lines = [self.urlsTextView.string componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *l in lines) {
        NSString *t = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length > 0) [urls addObject:t];
    }
    if (urls.count == 0) {
        [self showDownloadError:@"Vui lòng dán ít nhất 1 link Telegram."];
        return;
    }
    for (NSString *url in urls) {
        NSString *jid = [[[NSUUID UUID] UUIDString] substringToIndex:8];
        [self.jobs insertObject:[@{
            @"id": jid, @"url": url, @"status": @"queued", @"message": @"Trong hàng chờ (chưa tải)",
            @"progress": @0, @"downloaded": @0, @"total": @0, @"speed_bps": @0
        } mutableCopy] atIndex:0];
    }
    self.urlsTextView.string = @"";
    [self persistJobs];
    [self reloadJobsUI];
}

- (void)startQueuedJobs:(id)sender {
    if (!self.authorized) {
        [self openSetupSheet:nil];
        return;
    }
    // Start in reverse order so oldest queued items start first
    for (NSMutableDictionary *job in self.jobs.reverseObjectEnumerator) {
        if ([job[@"status"] isEqualToString:@"queued"]) {
            job[@"status"] = @"fetching";
            job[@"message"] = @"Đang bắt đầu...";
            [self sendCommand:@{@"cmd": @"download", @"id": job[@"id"], @"url": job[@"url"]}];
        }
    }
    [self persistJobs];
    [self reloadJobsUI];
}

- (void)removeQueuedJobAction:(NSButton *)sender {
    if (sender.tag < 0 || (NSUInteger)sender.tag >= self.jobs.count) return;
    [self.jobs removeObjectAtIndex:(NSUInteger)sender.tag];
    [self persistJobs];
    [self reloadJobsUI];
}

- (void)startDownload:(id)sender {
    self.downloadErrorLabel.hidden = YES;
    NSArray *lines = [self.urlsTextView.string componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *l in lines) {
        NSString *t = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length > 0) [urls addObject:t];
    }
    if (urls.count == 0) {
        [self showDownloadError:@"Vui lòng dán ít nhất 1 link Telegram."];
        return;
    }
    if (!self.authorized) {
        [self openSetupSheet:nil];
        return;
    }
    for (NSString *url in urls) {
        NSString *jid = [[[NSUUID UUID] UUIDString] substringToIndex:8];
        [self.jobs insertObject:[@{
            @"id": jid, @"url": url, @"status": @"queued", @"message": @"Đang chờ...",
            @"progress": @0, @"downloaded": @0, @"total": @0, @"speed_bps": @0
        } mutableCopy] atIndex:0];
        [self sendCommand:@{@"cmd": @"download", @"id": jid, @"url": url}];
    }
    self.urlsTextView.string = @"";
    [self persistJobs];
    [self reloadJobsUI];
}

- (void)cancelJobAction:(NSButton *)sender {
    if (sender.tag < 0 || (NSUInteger)sender.tag >= self.jobs.count) return;
    NSMutableDictionary *job = self.jobs[sender.tag];
    NSString *jid = job[@"id"];
    job[@"status"] = @"cancelled";
    job[@"message"] = @"Đang dừng...";
    job[@"speed_bps"] = @0;
    [self sendCommand:@{@"cmd": @"cancel", @"id": jid}];
    [self reloadJobsUI];
}

- (void)cancelAllJobs:(id)sender {
    for (NSMutableDictionary *job in self.jobs) {
        NSString *s = job[@"status"];
        if ([s isEqualToString:@"queued"] || [s isEqualToString:@"fetching"] || [s isEqualToString:@"downloading"]) {
            job[@"status"] = @"cancelled";
            job[@"message"] = @"Đang dừng...";
            job[@"speed_bps"] = @0;
        }
    }
    [self sendCommand:@{@"cmd": @"cancel_all"}];
    [self reloadJobsUI];
}

- (void)clearFinishedJobs:(id)sender {
    NSIndexSet *idx = [self.jobs indexesOfObjectsPassingTest:^BOOL(NSDictionary *j, NSUInteger i, BOOL *stop) {
        NSString *s = j[@"status"];
        return [s isEqualToString:@"done"] || [s isEqualToString:@"error"] || [s isEqualToString:@"cancelled"];
    }];
    [self.jobs removeObjectsAtIndexes:idx];
    [self persistJobs];
    [self reloadJobsUI];
}

- (void)namingChanged:(NSPopUpButton *)sender {
    NSString *mode = (sender.indexOfSelectedItem == 1) ? @"smart" : @"code";
    self.filenameTemplate = mode;
    [self sendCommand:@{@"cmd": @"set_filename_template", @"template": mode}];
}

- (void)chooseDownloadFolder:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.canCreateDirectories = YES;
    panel.prompt = @"Chọn thư mục";
    panel.message = @"Chọn thư mục lưu video Telegram";
    if (self.downloadDir.length > 0) {
        panel.directoryURL = [NSURL fileURLWithPath:self.downloadDir];
    }
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && panel.URL) {
            NSString *chosen = panel.URL.path;
            [self sendCommand:@{@"cmd": @"set_download_dir", @"path": chosen}];
        }
    }];
}

- (void)retryJobAction:(NSButton *)sender {
    if (sender.tag < 0 || (NSUInteger)sender.tag >= self.jobs.count) return;
    NSMutableDictionary *job = self.jobs[sender.tag];
    NSString *url = job[@"url"];
    if (url.length == 0) return;
    job[@"status"] = @"queued";
    job[@"message"] = @"Đang thử lại...";
    job[@"progress"] = @0;
    job[@"downloaded"] = @0;
    job[@"total"] = @0;
    job[@"speed_bps"] = @0;
    [self sendCommand:@{@"cmd": @"download", @"id": job[@"id"], @"url": url}];
    [self reloadJobsUI];
}

- (void)openDownloadFolder:(id)sender {
    NSString *dir = self.downloadDir.length > 0 ? self.downloadDir : [self.projectDir stringByAppendingPathComponent:@"downloads"];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:dir]];
}

- (void)openFileAction:(NSButton *)sender {
    if (sender.tag < 0 || (NSUInteger)sender.tag >= self.files.count) return;
    NSString *path = self.files[sender.tag][@"path"];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:path]];
}

- (void)airdropFileAction:(NSButton *)sender {
    if (sender.tag < 0 || (NSUInteger)sender.tag >= self.files.count) return;
    NSString *path = self.files[sender.tag][@"path"];
    NSURL *fileURL = [NSURL fileURLWithPath:path];
    NSSharingService *airdrop = [NSSharingService sharingServiceNamed:NSSharingServiceNameSendViaAirDrop];
    if (airdrop && [airdrop canPerformWithItems:@[fileURL]]) {
        [airdrop performWithItems:@[fileURL]];
    } else {
        NSSharingServicePicker *picker = [[NSSharingServicePicker alloc] initWithItems:@[fileURL]];
        [picker showRelativeToRect:sender.bounds ofView:sender preferredEdge:NSRectEdgeMinY];
    }
}

- (void)revealFileAction:(NSButton *)sender {
    if (sender.tag < 0 || (NSUInteger)sender.tag >= self.files.count) return;
    NSString *path = self.files[sender.tag][@"path"];
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]];
}

- (void)deleteAllFilesAction:(id)sender {
    if (self.files.count == 0) return;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleCritical;
    alert.messageText = [NSString stringWithFormat:@"Xóa vĩnh viễn tất cả %lu file?", (unsigned long)self.files.count];
    alert.informativeText = @"Toàn bộ video trong danh sách sẽ bị xóa tận gốc ngay lập tức và KHÔNG đi qua Thùng rác. Không thể hoàn tác.";
    [alert addButtonWithTitle:@"Xóa vĩnh viễn tất cả"];
    [alert addButtonWithTitle:@"Hủy"];
    alert.buttons.firstObject.hasDestructiveAction = YES;

    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse returnCode) {
        if (returnCode == NSAlertFirstButtonReturn) {
            [self.thumbCache removeAllObjects];
            [self.metaCache removeAllObjects];
            [self sendCommand:@{@"cmd": @"delete_all_files"}];
        }
    }];
}

- (void)deleteFileAction:(NSButton *)sender {
    if (sender.tag < 0 || (NSUInteger)sender.tag >= self.files.count) return;
    NSDictionary *f = self.files[sender.tag];
    NSString *name = f[@"name"] ?: @"";
    NSString *path = f[@"path"] ?: @"";

    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleCritical;
    alert.messageText = [NSString stringWithFormat:@"Xóa vĩnh viễn \"%@\"?", name];
    alert.informativeText = @"File sẽ bị xóa tận gốc ngay lập tức và KHÔNG đi qua Thùng rác. Không thể hoàn tác.";
    [alert addButtonWithTitle:@"Xóa vĩnh viễn"];
    [alert addButtonWithTitle:@"Hủy"];
    alert.buttons.firstObject.hasDestructiveAction = YES;

    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse returnCode) {
        if (returnCode == NSAlertFirstButtonReturn) {
            if (path.length > 0) {
                [self.thumbCache removeObjectForKey:path];
                [self.metaCache removeObjectForKey:path];
            }
            [self sendCommand:@{@"cmd": @"delete_file", @"name": name}];
        }
    }];
}

#pragma mark - Setup / Login Sheet

- (void)openSetupSheet:(id)sender {
    if (!self.setupSheet) {
        [self buildSetupSheet];
    }
    if (self.apiId.length > 0 && self.apiIdField.stringValue.length == 0) {
        self.apiIdField.stringValue = self.apiId;
    }
    [self refreshSetupSheetState];
    if (self.window.attachedSheet == nil) {
        [self.window beginSheet:self.setupSheet completionHandler:nil];
    }
}

- (void)closeSetupSheet:(id)sender {
    if (self.setupSheet) {
        [self.window endSheet:self.setupSheet];
    }
}

- (void)buildSetupSheet {
    self.setupSheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 520)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    NSView *cv = self.setupSheet.contentView;
    NSStackView *stack = [[NSStackView alloc] init];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [cv addSubview:stack];

    NSTextField *hdr = [NSTextField labelWithString:@"Thiết lập & Đăng nhập Telegram"];
    hdr.font = [NSFont systemFontOfSize:16 weight:NSFontWeightSemibold];
    [stack addArrangedSubview:hdr];

    // Logged-in section
    self.loggedInSection = [[NSView alloc] init];
    self.loggedInSection.translatesAutoresizingMaskIntoConstraints = NO;
    NSStackView *liRow = [[NSStackView alloc] init];
    liRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    liRow.translatesAutoresizingMaskIntoConstraints = NO;
    self.loggedInUserLabel = [NSTextField labelWithString:@""];
    self.loggedInUserLabel.textColor = [NSColor systemGreenColor];
    self.loggedInUserLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    NSView *liSp = [[NSView alloc] init];
    [liSp setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *logoutBtn = [NSButton buttonWithTitle:@"Đăng xuất" target:self action:@selector(logoutAction:)];
    [liRow addArrangedSubview:self.loggedInUserLabel];
    [liRow addArrangedSubview:liSp];
    [liRow addArrangedSubview:logoutBtn];
    [self.loggedInSection addSubview:liRow];
    [NSLayoutConstraint activateConstraints:@[
        [liRow.topAnchor constraintEqualToAnchor:self.loggedInSection.topAnchor],
        [liRow.leadingAnchor constraintEqualToAnchor:self.loggedInSection.leadingAnchor],
        [liRow.trailingAnchor constraintEqualToAnchor:self.loggedInSection.trailingAnchor],
        [liRow.bottomAnchor constraintEqualToAnchor:self.loggedInSection.bottomAnchor],
    ]];
    [stack addArrangedSubview:self.loggedInSection];
    [self.loggedInSection.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    // Logged-out section
    NSStackView *lo = [[NSStackView alloc] init];
    lo.orientation = NSUserInterfaceLayoutOrientationVertical;
    lo.alignment = NSLayoutAttributeLeading;
    lo.spacing = 10;
    lo.translatesAutoresizingMaskIntoConstraints = NO;
    self.loggedOutSection = lo;

    NSTextField *hint = [NSTextField wrappingLabelWithString:@"Lấy API_ID và API_HASH miễn phí tại my.telegram.org → API development tools. Dữ liệu chỉ lưu cục bộ trên máy Mac."];
    hint.font = [NSFont systemFontOfSize:12];
    hint.textColor = [NSColor secondaryLabelColor];
    [lo addArrangedSubview:hint];

    NSStackView *apiGrid = [[NSStackView alloc] init];
    apiGrid.orientation = NSUserInterfaceLayoutOrientationVertical;
    apiGrid.alignment = NSLayoutAttributeLeading;
    apiGrid.spacing = 6;
    apiGrid.translatesAutoresizingMaskIntoConstraints = NO;

    NSTextField *apiIdLabel = [NSTextField labelWithString:@"API_ID (dãy số)"];
    apiIdLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    self.apiIdField = [[NSTextField alloc] init];
    self.apiIdField.placeholderString = @"Ví dụ: 12345678";
    self.apiIdField.translatesAutoresizingMaskIntoConstraints = NO;

    NSTextField *apiHashLabel = [NSTextField labelWithString:@"API_HASH (chuỗi ký tự)"];
    apiHashLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    self.apiHashField = [[NSTextField alloc] init];
    self.apiHashField.placeholderString = @"Ví dụ: 0123456789abcdef0123456789abcdef";
    self.apiHashField.translatesAutoresizingMaskIntoConstraints = NO;

    [apiGrid addArrangedSubview:apiIdLabel];
    [apiGrid addArrangedSubview:self.apiIdField];
    [apiGrid addArrangedSubview:apiHashLabel];
    [apiGrid addArrangedSubview:self.apiHashField];
    [lo addArrangedSubview:apiGrid];
    [apiGrid.widthAnchor constraintEqualToAnchor:lo.widthAnchor].active = YES;
    [self.apiIdField.widthAnchor constraintEqualToAnchor:apiGrid.widthAnchor].active = YES;
    [self.apiHashField.widthAnchor constraintEqualToAnchor:apiGrid.widthAnchor].active = YES;
    [self.apiIdField.heightAnchor constraintEqualToConstant:26].active = YES;
    [self.apiHashField.heightAnchor constraintEqualToConstant:26].active = YES;

    NSStackView *saveRow = [[NSStackView alloc] init];
    saveRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    saveRow.spacing = 10;
    NSButton *saveBtn = [NSButton buttonWithTitle:@"Lưu cấu hình" target:self action:@selector(saveConfigAction:)];
    if (@available(macOS 11.0, *)) saveBtn.bezelColor = TelegramBlue();
    NSButton *openWebBtn = [NSButton buttonWithTitle:@"Mở my.telegram.org" target:self action:@selector(openMyTelegram:)];
    [saveRow addArrangedSubview:saveBtn];
    [saveRow addArrangedSubview:openWebBtn];
    [lo addArrangedSubview:saveRow];

    // Phone section
    NSStackView *phoneSt = [[NSStackView alloc] init];
    phoneSt.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    phoneSt.spacing = 8;
    self.phoneField = [[NSTextField alloc] init];
    self.phoneField.placeholderString = @"+84912345678";
    NSButton *sendBtn = [NSButton buttonWithTitle:@"Gửi mã OTP" target:self action:@selector(sendCodeAction:)];
    [phoneSt addArrangedSubview:self.phoneField];
    [phoneSt addArrangedSubview:sendBtn];
    self.phoneSection = phoneSt;
    [lo addArrangedSubview:phoneSt];
    [phoneSt.widthAnchor constraintEqualToAnchor:lo.widthAnchor].active = YES;

    // Code & 2FA section (stacked vertically so fields never collapse)
    NSStackView *codeSt = [[NSStackView alloc] init];
    codeSt.orientation = NSUserInterfaceLayoutOrientationVertical;
    codeSt.alignment = NSLayoutAttributeLeading;
    codeSt.spacing = 6;
    codeSt.translatesAutoresizingMaskIntoConstraints = NO;

    NSTextField *otpLabel = [NSTextField labelWithString:@"Mã OTP (từ tin nhắn Telegram)"];
    otpLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    self.otpField = [[NSTextField alloc] init];
    self.otpField.placeholderString = @"Ví dụ: 12345";
    self.otpField.translatesAutoresizingMaskIntoConstraints = NO;

    NSTextField *twoFaLabel = [NSTextField labelWithString:@"Mật khẩu 2FA (nếu tài khoản có bật xác minh 2 bước)"];
    twoFaLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    self.twoFaField = [[NSSecureTextField alloc] init];
    self.twoFaField.placeholderString = @"Nhập mật khẩu 2FA";
    self.twoFaField.translatesAutoresizingMaskIntoConstraints = NO;

    NSButton *verifyBtn = [NSButton buttonWithTitle:@"Xác nhận đăng nhập" target:self action:@selector(verifyCodeAction:)];
    if (@available(macOS 11.0, *)) verifyBtn.bezelColor = TelegramBlue();

    [codeSt addArrangedSubview:otpLabel];
    [codeSt addArrangedSubview:self.otpField];
    [codeSt addArrangedSubview:twoFaLabel];
    [codeSt addArrangedSubview:self.twoFaField];
    [codeSt addArrangedSubview:verifyBtn];
    self.codeSection = codeSt;
    [lo addArrangedSubview:codeSt];
    [codeSt.widthAnchor constraintEqualToAnchor:lo.widthAnchor].active = YES;
    [self.otpField.widthAnchor constraintEqualToAnchor:codeSt.widthAnchor].active = YES;
    [self.twoFaField.widthAnchor constraintEqualToAnchor:codeSt.widthAnchor].active = YES;
    [self.otpField.heightAnchor constraintEqualToConstant:26].active = YES;
    [self.twoFaField.heightAnchor constraintEqualToConstant:26].active = YES;

    [stack addArrangedSubview:lo];
    [lo.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    self.setupFeedbackLabel = [NSTextField wrappingLabelWithString:@""];
    self.setupFeedbackLabel.font = [NSFont systemFontOfSize:12];
    self.setupFeedbackLabel.hidden = YES;
    [stack addArrangedSubview:self.setupFeedbackLabel];

    NSStackView *footer = [[NSStackView alloc] init];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    NSView *fSp = [[NSView alloc] init];
    [fSp setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *closeBtn = [NSButton buttonWithTitle:@"Đóng" target:self action:@selector(closeSetupSheet:)];
    closeBtn.keyEquivalent = @"\033";
    [footer addArrangedSubview:fSp];
    [footer addArrangedSubview:closeBtn];
    [stack addArrangedSubview:footer];
    [footer.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:cv.topAnchor constant:18],
        [stack.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-20],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:cv.bottomAnchor constant:-16],
    ]];
}

- (void)refreshSetupSheetState {
    if (!self.setupSheet) return;
    self.loggedInSection.hidden = !self.authorized;
    self.loggedOutSection.hidden = self.authorized;
    self.phoneSection.hidden = !self.configured;
    self.codeSection.hidden = !self.codeSent;
    if (self.authorized) {
        self.loggedInUserLabel.stringValue = self.userHandle.length > 0
            ? [NSString stringWithFormat:@"✓ Đã đăng nhập: %@ (@%@)", self.userName, self.userHandle]
            : [NSString stringWithFormat:@"✓ Đã đăng nhập: %@", self.userName];
    }
}

- (void)setSetupFeedback:(NSString *)msg isError:(BOOL)isError {
    if (!self.setupFeedbackLabel) return;
    self.setupFeedbackLabel.stringValue = msg ?: @"";
    self.setupFeedbackLabel.textColor = isError ? [NSColor systemRedColor] : [NSColor systemGreenColor];
    self.setupFeedbackLabel.hidden = (msg.length == 0);
}

- (void)openMyTelegram:(id)sender {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://my.telegram.org"]];
}

- (void)saveConfigAction:(id)sender {
    [self setSetupFeedback:@"" isError:NO];
    [self sendCommand:@{
        @"cmd": @"save_config",
        @"api_id": self.apiIdField.stringValue ?: @"",
        @"api_hash": self.apiHashField.stringValue ?: @"",
    }];
}

- (void)sendCodeAction:(id)sender {
    [self setSetupFeedback:@"" isError:NO];
    [self sendCommand:@{@"cmd": @"send_code", @"phone": self.phoneField.stringValue ?: @""}];
}

- (void)verifyCodeAction:(id)sender {
    [self setSetupFeedback:@"" isError:NO];
    [self sendCommand:@{
        @"cmd": @"verify_code",
        @"code": self.otpField.stringValue ?: @"",
        @"password": self.twoFaField.stringValue ?: @"",
    }];
}

- (void)logoutAction:(id)sender {
    [self setSetupFeedback:@"" isError:NO];
    [self sendCommand:@{@"cmd": @"logout"}];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
