// SPDX-License-Identifier: BSD-2-Clause-Patent
// Native macOS Sequoia WebKit browser (WKWebView / Safari 18.6 engine) for Firefly ROC-RK3588S-PC.
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

static NSString *const kHomeURL = @"https://www.apple.com/";

static NSURL *resolveUserInput(NSString *raw) {
    NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (s.length == 0) return [NSURL URLWithString:kHomeURL];
    if ([s containsString:@"://"]) {
        NSURL *u = [NSURL URLWithString:s];
        if (u) return u;
    }
    if (![s containsString:@" "] && ([s containsString:@"."] || [s hasPrefix:@"localhost"])) {
        NSURL *u = [NSURL URLWithString:[@"https://" stringByAppendingString:s]];
        if (u) return u;
    }
    NSString *q = [s stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    return [NSURL URLWithString:[NSString stringWithFormat:@"https://duckduckgo.com/?q=%@", q ?: @""]];
}

@interface BrowserTab : NSObject <WKNavigationDelegate, WKUIDelegate>
@property (strong) WKWebView *webView;
@property (weak) NSTabViewItem *tabItem;
@property (copy) void (^onUpdate)(BrowserTab *tab);
@end

@implementation BrowserTab
- (instancetype)initWithConfiguration:(WKWebViewConfiguration *)cfg {
    if ((self = [super init])) {
        _webView = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 1280, 720) configuration:cfg];
        _webView.navigationDelegate = self;
        _webView.UIDelegate = self;
        _webView.allowsBackForwardNavigationGestures = YES;
        _webView.customUserAgent = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15";
        [_webView addObserver:self forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:NULL];
        [_webView addObserver:self forKeyPath:@"URL" options:NSKeyValueObservingOptionNew context:NULL];
        [_webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:NULL];
        [_webView addObserver:self forKeyPath:@"loading" options:NSKeyValueObservingOptionNew context:NULL];
    }
    return self;
}
- (void)dealloc {
    [_webView removeObserver:self forKeyPath:@"title"];
    [_webView removeObserver:self forKeyPath:@"URL"];
    [_webView removeObserver:self forKeyPath:@"estimatedProgress"];
    [_webView removeObserver:self forKeyPath:@"loading"];
}
- (void)observeValueForKeyPath:(NSString *)kp ofObject:(id)obj change:(NSDictionary *)chg context:(void *)ctx {
    (void)kp; (void)obj; (void)chg; (void)ctx;
    if (self.tabItem && self.webView.title.length > 0) {
        NSString *t = self.webView.title;
        if (t.length > 26) t = [[t substringToIndex:25] stringByAppendingString:@"…"];
        self.tabItem.label = t;
    }
    if (self.onUpdate) self.onUpdate(self);
}
- (WKWebView *)webView:(WKWebView *)wv createWebViewWithConfiguration:(WKWebViewConfiguration *)cfg
   forNavigationAction:(WKNavigationAction *)act windowFeatures:(WKWindowFeatures *)wf {
    (void)cfg; (void)wf;
    if (!act.targetFrame.isMainFrame && act.request.URL) {
        [wv loadRequest:act.request];
    }
    return nil;
}
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, NSTabViewDelegate, NSTextFieldDelegate>
@property (strong) NSWindow *window;
@property (strong) NSTabView *tabView;
@property (strong) NSTextField *urlField;
@property (strong) NSButton *backBtn;
@property (strong) NSButton *fwdBtn;
@property (strong) NSButton *reloadBtn;
@property (strong) NSProgressIndicator *progress;
@property (strong) NSMutableArray<BrowserTab *> *tabs;
@property (strong) WKWebViewConfiguration *sharedCfg;
@property (copy) NSString *initialURL;
@end

@implementation AppDelegate
- (BrowserTab *)currentTab {
    NSTabViewItem *item = self.tabView.selectedTabViewItem;
    for (BrowserTab *t in self.tabs) {
        if (t.tabItem == item) return t;
    }
    return nil;
}
- (void)syncUIForTab:(BrowserTab *)tab {
    if (!tab || tab != [self currentTab]) return;
    self.backBtn.enabled = tab.webView.canGoBack;
    self.fwdBtn.enabled = tab.webView.canGoForward;
    self.reloadBtn.title = tab.webView.isLoading ? @"✕" : @"↻";
    if (tab.webView.URL && self.window.firstResponder != self.urlField.currentEditor) {
        self.urlField.stringValue = tab.webView.URL.absoluteString ?: @"";
    }
    double p = tab.webView.estimatedProgress;
    self.progress.hidden = (!tab.webView.isLoading || p >= 1.0);
    self.progress.doubleValue = p * 100.0;
    NSString *title = tab.webView.title;
    self.window.title = (title.length > 0) ? [NSString stringWithFormat:@"%@ — Firefly Browser", title] : @"Firefly Browser";
}
- (BrowserTab *)addTabWithURL:(NSURL *)url select:(BOOL)select {
    BrowserTab *tab = [[BrowserTab alloc] initWithConfiguration:self.sharedCfg];
    NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:[[NSUUID UUID] UUIDString]];
    item.label = @"New Tab";
    item.view = tab.webView;
    tab.tabItem = item;
    __weak typeof(self) ws = self;
    tab.onUpdate = ^(BrowserTab *t) { [ws syncUIForTab:t]; };
    [self.tabs addObject:tab];
    [self.tabView addTabViewItem:item];
    if (select) [self.tabView selectTabViewItem:item];
    if (url) [tab.webView loadRequest:[NSURLRequest requestWithURL:url]];
    [self syncUIForTab:tab];
    return tab;
}
- (void)buildMenu {
    NSMenu *menubar = [[NSMenu alloc] init];
    NSMenuItem *appMenuItem = [[NSMenuItem alloc] init];
    [menubar addItem:appMenuItem];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"Firefly Browser"];
    [appMenu addItemWithTitle:@"About Firefly Browser" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Quit Firefly Browser" action:@selector(terminate:) keyEquivalent:@"q"];
    appMenuItem.submenu = appMenu;

    NSMenuItem *fileItem = [[NSMenuItem alloc] init];
    [menubar addItem:fileItem];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    [fileMenu addItemWithTitle:@"New Tab" action:@selector(newTab:) keyEquivalent:@"t"];
    [fileMenu addItemWithTitle:@"Close Tab" action:@selector(closeTab:) keyEquivalent:@"w"];
    [fileMenu addItemWithTitle:@"Open Location…" action:@selector(focusURL:) keyEquivalent:@"l"];
    fileItem.submenu = fileMenu;

    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    [menubar addItem:editItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;

    NSMenuItem *viewItem = [[NSMenuItem alloc] init];
    [menubar addItem:viewItem];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"View"];
    [viewMenu addItemWithTitle:@"Reload Page" action:@selector(reloadOrStop:) keyEquivalent:@"r"];
    [viewMenu addItemWithTitle:@"Zoom In" action:@selector(zoomIn:) keyEquivalent:@"+"];
    [viewMenu addItemWithTitle:@"Zoom Out" action:@selector(zoomOut:) keyEquivalent:@"-"];
    [viewMenu addItemWithTitle:@"Actual Size" action:@selector(zoomReset:) keyEquivalent:@"0"];
    viewItem.submenu = viewMenu;

    [NSApp setMainMenu:menubar];
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    (void)n;
    self.tabs = [NSMutableArray array];
    self.sharedCfg = [[WKWebViewConfiguration alloc] init];
    self.sharedCfg.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    [self.sharedCfg.preferences setValue:@YES forKey:@"developerExtrasEnabled"];

    [self buildMenu];
    NSRect frame = NSMakeRect(80, 60, 1280, 800);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                         NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable)
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"Firefly Browser";
    self.window.minSize = NSMakeSize(640, 420);
    NSView *root = self.window.contentView;

    NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(0, frame.size.height - 42, frame.size.width, 42)];
    bar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [root addSubview:bar];

    self.backBtn = [NSButton buttonWithTitle:@"◀" target:self action:@selector(goBack:)];
    self.backBtn.frame = NSMakeRect(8, 7, 32, 28);
    self.backBtn.bezelStyle = NSBezelStyleRounded;
    [bar addSubview:self.backBtn];

    self.fwdBtn = [NSButton buttonWithTitle:@"▶" target:self action:@selector(goForward:)];
    self.fwdBtn.frame = NSMakeRect(42, 7, 32, 28);
    self.fwdBtn.bezelStyle = NSBezelStyleRounded;
    [bar addSubview:self.fwdBtn];

    self.reloadBtn = [NSButton buttonWithTitle:@"↻" target:self action:@selector(reloadOrStop:)];
    self.reloadBtn.frame = NSMakeRect(76, 7, 32, 28);
    self.reloadBtn.bezelStyle = NSBezelStyleRounded;
    [bar addSubview:self.reloadBtn];

    NSButton *homeBtn = [NSButton buttonWithTitle:@"⌂" target:self action:@selector(goHome:)];
    homeBtn.frame = NSMakeRect(110, 7, 32, 28);
    homeBtn.bezelStyle = NSBezelStyleRounded;
    [bar addSubview:homeBtn];

    self.urlField = [[NSTextField alloc] initWithFrame:NSMakeRect(150, 9, frame.size.width - 202, 24)];
    self.urlField.autoresizingMask = NSViewWidthSizable;
    self.urlField.placeholderString = @"Enter URL or search…";
    self.urlField.delegate = self;
    self.urlField.target = self;
    self.urlField.action = @selector(navigateFromField:);
    self.urlField.bezelStyle = NSTextFieldRoundedBezel;
    [bar addSubview:self.urlField];

    NSButton *addBtn = [NSButton buttonWithTitle:@"+" target:self action:@selector(newTab:)];
    addBtn.frame = NSMakeRect(frame.size.width - 42, 7, 32, 28);
    addBtn.autoresizingMask = NSViewMinXMargin;
    addBtn.bezelStyle = NSBezelStyleRounded;
    [bar addSubview:addBtn];

    self.progress = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, frame.size.height - 44, frame.size.width, 3)];
    self.progress.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.progress.indeterminate = NO;
    self.progress.minValue = 0;
    self.progress.maxValue = 100;
    self.progress.hidden = YES;
    [root addSubview:self.progress];

    self.tabView = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height - 44)];
    self.tabView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.tabView.tabViewType = NSTopTabsBezelBorder;
    self.tabView.delegate = self;
    [root addSubview:self.tabView];

    NSURL *startURL = resolveUserInput(self.initialURL ?: kHomeURL);
    [self addTabWithURL:startURL select:YES];

    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}
- (void)tabView:(NSTabView *)tv didSelectTabViewItem:(NSTabViewItem *)item {
    (void)tv; (void)item;
    [self syncUIForTab:[self currentTab]];
}
- (void)navigateFromField:(id)sender {
    (void)sender;
    BrowserTab *t = [self currentTab];
    if (t) [t.webView loadRequest:[NSURLRequest requestWithURL:resolveUserInput(self.urlField.stringValue)]];
}
- (void)goBack:(id)s { (void)s; [[self currentTab].webView goBack]; }
- (void)goForward:(id)s { (void)s; [[self currentTab].webView goForward]; }
- (void)goHome:(id)s { (void)s; [[self currentTab].webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:kHomeURL]]]; }
- (void)reloadOrStop:(id)s {
    (void)s;
    WKWebView *wv = [self currentTab].webView;
    if (wv.isLoading) [wv stopLoading]; else [wv reload];
}
- (void)newTab:(id)s { (void)s; [self addTabWithURL:[NSURL URLWithString:kHomeURL] select:YES]; [self focusURL:nil]; }
- (void)closeTab:(id)s {
    (void)s;
    BrowserTab *t = [self currentTab];
    if (!t) return;
    if (self.tabs.count <= 1) { [self.window close]; return; }
    [self.tabView removeTabViewItem:t.tabItem];
    [self.tabs removeObject:t];
    [self syncUIForTab:[self currentTab]];
}
- (void)focusURL:(id)s { (void)s; [self.window makeFirstResponder:self.urlField]; [self.urlField selectText:nil]; }
- (void)zoomIn:(id)s { (void)s; WKWebView *wv = [self currentTab].webView; wv.pageZoom = MIN(3.0, wv.pageZoom + 0.15); }
- (void)zoomOut:(id)s { (void)s; WKWebView *wv = [self currentTab].webView; wv.pageZoom = MAX(0.5, wv.pageZoom - 0.15); }
- (void)zoomReset:(id)s { (void)s; [self currentTab].webView.pageZoom = 1.0; }
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { (void)app; return YES; }
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls {
    (void)app;
    if (!self.tabView) {
        if (urls.count > 0) self.initialURL = urls.firstObject.absoluteString;
        return;
    }
    for (NSURL *u in urls) {
        [self addTabWithURL:u select:YES];
    }
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}
@end

@interface SelfTestNav : NSObject <WKNavigationDelegate>
@property (assign) int done;
@property (copy) NSString *result;
@end
@implementation SelfTestNav
- (void)webView:(WKWebView *)wv didFinishNavigation:(WKNavigation *)nav {
    (void)nav;
    [wv evaluateJavaScript:@"document.title" completionHandler:^(id res, NSError *err) {
        self.result = err ? err.localizedDescription : [NSString stringWithFormat:@"%@", res ?: @""];
        self.done = 1;
    }];
}
- (void)webView:(WKWebView *)wv didFailNavigation:(WKNavigation *)nav withError:(NSError *)e {
    (void)wv; (void)nav; self.result = e.localizedDescription; self.done = 2;
}
- (void)webView:(WKWebView *)wv didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)e {
    (void)wv; (void)nav; self.result = e.localizedDescription; self.done = 2;
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *urlArg = nil;
        BOOL selfTest = NO;
        for (int i = 1; i < argc; i++) {
            if (strcmp(argv[i], "--self-test") == 0) selfTest = YES;
            else if (argv[i][0] != '-') urlArg = [NSString stringWithUTF8String:argv[i]];
        }
        if (selfTest) {
            [NSApplication sharedApplication];
            [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
            WKWebView *wv = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 800, 600)];
            SelfTestNav *nav = [[SelfTestNav alloc] init];
            wv.navigationDelegate = nav;
            [wv loadRequest:[NSURLRequest requestWithURL:resolveUserInput(urlArg ?: @"https://www.apple.com/library/test/success.html")]];
            NSDate *end = [NSDate dateWithTimeIntervalSinceNow:12];
            while (!nav.done && [[NSDate date] compare:end] == NSOrderedAscending) {
                [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
            }
            printf("BROWSER_SELFTEST status=%d title=%s\n", nav.done, (nav.result ?: @"timeout").UTF8String);
            return (nav.done == 1) ? 0 : 1;
        }
        AppDelegate *del = [[AppDelegate alloc] init];
        del.initialURL = urlArg;
        NSApplication *app = [NSApplication sharedApplication];
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        app.delegate = del;
        [app run];
    }
    return 0;
}
