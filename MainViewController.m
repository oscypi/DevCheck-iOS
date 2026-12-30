#import "MainViewController.h"
#import "SysProbe.h"
#import "ChartsAndViews.h"
#import "DCLoc.h"
#import <CoreMotion/CoreMotion.h>
#import <AudioToolbox/AudioToolbox.h>
#import <signal.h>

typedef NS_ENUM(NSInteger, DCTab) {
    DCTabDashboard = 0,
    DCTabHardware  = 1,
    DCTabSystem    = 2,
    DCTabBattery   = 3,
    DCTabNetwork   = 4,
    DCTabProcesses = 5,
    DCTabSensors   = 6,
    DCTabJailbreak = 7,
    DCTabTools     = 8,
    DCTabCount     = 9
};

@interface MainViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>

@property (nonatomic, assign) DCTab currentTab;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UILabel *headerSubtitle;
@property (nonatomic, strong) UIButton *langBtn;
@property (nonatomic, strong) UIButton *exportBtn;
@property (nonatomic, strong) UIScrollView *tabBarView;
@property (nonatomic, strong) UIView *tabIndicator;
@property (nonatomic, strong) NSArray<UIButton *> *tabButtons;
@property (nonatomic, strong) UIView *contentContainer;

// Scrollable pages
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *scrollContent;

// Dashboard live widgets
@property (nonatomic, strong) DCLineChartView *cpuChart;
@property (nonatomic, strong) DCLineChartView *ramChart;
@property (nonatomic, strong) DCLineChartView *netChart;
@property (nonatomic, strong) UILabel *dashCpuBig;
@property (nonatomic, strong) UILabel *dashCpuSub;
@property (nonatomic, strong) NSMutableArray<DCProgressBarView *> *dashCoreBars;
@property (nonatomic, strong) NSMutableArray<UILabel *> *dashCoreLabels;
@property (nonatomic, strong) UILabel *dashRamBig;
@property (nonatomic, strong) UILabel *dashRamSub;
@property (nonatomic, strong) DCProgressBarView *dashRamBar;
@property (nonatomic, strong) UILabel *dashBatBig;
@property (nonatomic, strong) UILabel *dashBatSub;
@property (nonatomic, strong) DCProgressBarView *dashBatBar;
@property (nonatomic, strong) UILabel *dashNetBig;
@property (nonatomic, strong) UILabel *dashNetSub;
@property (nonatomic, strong) UILabel *dashStorageText;
@property (nonatomic, strong) DCProgressBarView *dashStorageBar;
@property (nonatomic, strong) UILabel *dashSysText;

// Battery live chart
@property (nonatomic, strong) DCLineChartView *batChart;
@property (nonatomic, strong) UILabel *batLiveLabel;

// Network live widgets
@property (nonatomic, strong) DCLineChartView *netTabChart;
@property (nonatomic, strong) UILabel *netTabLiveLabel;
@property (nonatomic, strong) UILabel *pingResultLabel;

// Tools benchmark results
@property (nonatomic, strong) UILabel *benchResultLabel;
@property (nonatomic, copy) NSString *lastBenchSummary;

// Processes tab
@property (nonatomic, strong) UIView *procContainer;
@property (nonatomic, strong) UISearchBar *procSearchBar;
@property (nonatomic, strong) UISegmentedControl *procSortControl;
@property (nonatomic, strong) UIButton *procPauseBtn;
@property (nonatomic, strong) UILabel *procSummaryLabel;
@property (nonatomic, strong) UITableView *procTableView;
@property (nonatomic, strong) NSArray<DCProcessInfo *> *allProcs;
@property (nonatomic, strong) NSArray<DCProcessInfo *> *filteredProcs;
@property (nonatomic, assign) BOOL procPaused;

// Sensors tab
@property (nonatomic, strong) CMMotionManager *motionManager;
@property (nonatomic, strong) UILabel *accelLabel;
@property (nonatomic, strong) UILabel *gyroLabel;
@property (nonatomic, strong) UILabel *magLabel;
@property (nonatomic, strong) UILabel *attLabel;
@property (nonatomic, strong) DCProgressBarView *accelXBar;
@property (nonatomic, strong) DCProgressBarView *accelYBar;
@property (nonatomic, strong) DCProgressBarView *accelZBar;
@property (nonatomic, strong) UILabel *thermalLiveLabel;
@property (nonatomic, strong) UILabel *envLiveLabel;

// Cached data
@property (nonatomic, strong) NSArray<DCAppInfo *> *cachedApps;
@property (nonatomic, strong) NSArray<NSDictionary *> *cachedCrashLogs;
@property (nonatomic, strong) NSArray<NSDictionary *> *cachedTweaks;
@property (nonatomic, strong) NSArray<NSDictionary *> *cachedDpkg;

// Timers
@property (nonatomic, strong) NSTimer *refreshTimer;
@property (nonatomic, assign) CGFloat lastLayoutWidth;

@end

@implementation MainViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DC_BG;
    _currentTab = DCTabDashboard;
    _motionManager = [[CMMotionManager alloc] init];
    _dashCoreBars = [NSMutableArray array];
    _dashCoreLabels = [NSMutableArray array];
    _lastBenchSummary = DCL(@"bench_hint");

    [self buildHeaderAndTabs];
    [self buildContentContainers];
    [self switchToTab:DCTabDashboard];

    [[SysProbe shared] sampleCPU];
    [[SysProbe shared] sampleNetworkThroughput];

    _refreshTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                     target:self
                                                   selector:@selector(onTick)
                                                   userInfo:nil
                                                    repeats:YES];
}

- (void)dealloc {
    [_refreshTimer invalidate];
    [self stopSensors];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Header & Tab Bar

- (CGFloat)topSafeInset {
    if ([self.view respondsToSelector:@selector(safeAreaInsets)]) {
        UIEdgeInsets ins = ((UIEdgeInsets (*)(id, SEL))[self.view methodForSelector:@selector(safeAreaInsets)])(self.view, @selector(safeAreaInsets));
        return MAX(20.0, ins.top);
    }
    return 20.0;
}

- (void)buildHeaderAndTabs {
    _headerView = [[UIView alloc] initWithFrame:CGRectZero];
    _headerView.backgroundColor = DC_HEADER;
    [self.view addSubview:_headerView];

    UILabel *titleLbl = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLbl.tag = 9000;
    titleLbl.text = @"DevCheck";
    titleLbl.font = [UIFont boldSystemFontOfSize:22];
    titleLbl.textColor = DC_ACCENT;
    [_headerView addSubview:titleLbl];

    NSDictionary *sys = [[SysProbe shared] systemInfo];
    NSString *rootTag = (geteuid() == 0) ? @"  •  ROOT" : @"";
    _headerSubtitle = [[UILabel alloc] initWithFrame:CGRectZero];
    _headerSubtitle.text = [NSString stringWithFormat:@"%@  •  iOS %@ (%@)%@",
                            sys[@"marketingModel"], sys[@"osVersion"], sys[@"osBuild"], rootTag];
    _headerSubtitle.font = [UIFont systemFontOfSize:13];
    _headerSubtitle.textColor = (geteuid() == 0) ? DC_GREEN : DC_SUBTEXT;
    _headerSubtitle.adjustsFontSizeToFitWidth = YES;
    _headerSubtitle.minimumScaleFactor = 0.7;
    [_headerView addSubview:_headerSubtitle];

    _langBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _langBtn.backgroundColor = DC_CARD_ALT;
    _langBtn.layer.cornerRadius = 7;
    _langBtn.layer.borderColor = DC_BORDER.CGColor;
    _langBtn.layer.borderWidth = 1;
    [_langBtn setTitle:[DCLoc shared].languageCode.uppercaseString forState:UIControlStateNormal];
    [_langBtn setTitleColor:DC_GREEN forState:UIControlStateNormal];
    _langBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [_langBtn addTarget:self action:@selector(chooseLanguageTapped) forControlEvents:UIControlEventTouchUpInside];
    [_headerView addSubview:_langBtn];

    _exportBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _exportBtn.tag = 9001;
    _exportBtn.backgroundColor = DC_CARD_ALT;
    _exportBtn.layer.cornerRadius = 7;
    _exportBtn.layer.borderColor = DC_BORDER.CGColor;
    _exportBtn.layer.borderWidth = 1;
    [_exportBtn setTitle:DCL(@"btn_export") forState:UIControlStateNormal];
    [_exportBtn setTitleColor:DC_ACCENT forState:UIControlStateNormal];
    _exportBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [_exportBtn addTarget:self action:@selector(exportReportTapped) forControlEvents:UIControlEventTouchUpInside];
    [_headerView addSubview:_exportBtn];

    _tabBarView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _tabBarView.backgroundColor = DC_HEADER;
    _tabBarView.showsHorizontalScrollIndicator = NO;
    [self.view addSubview:_tabBarView];

    UIView *sep = [[UIView alloc] initWithFrame:CGRectZero];
    sep.tag = 9002;
    sep.backgroundColor = DC_BORDER;
    [_tabBarView addSubview:sep];

    NSArray<NSString *> *tabKeys = @[@"tab_dashboard", @"tab_hardware", @"tab_system", @"tab_battery",
                                     @"tab_network", @"tab_processes", @"tab_sensors", @"tab_jailbreak", @"tab_tools"];
    NSMutableArray *btns = [NSMutableArray array];
    for (NSInteger i = 0; i < tabKeys.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = i;
        [b setTitle:DCL(tabKeys[i]) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.75;
        [b setTitleColor:DC_SUBTEXT forState:UIControlStateNormal];
        [b addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_tabBarView addSubview:b];
        [btns addObject:b];
    }
    _tabButtons = btns;

    _tabIndicator = [[UIView alloc] initWithFrame:CGRectZero];
    _tabIndicator.backgroundColor = DC_ACCENT;
    [_tabBarView addSubview:_tabIndicator];
}

- (void)chooseLanguageTapped {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:DCL(@"lang_title") message:nil preferredStyle:UIAlertControllerStyleAlert];
    for (NSDictionary *lang in [[DCLoc shared] supportedLanguages]) {
        [ac addAction:[UIAlertAction actionWithTitle:lang[@"name"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [DCLoc shared].languageCode = lang[@"code"];
            [self refreshLocalizedUI];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:DCL(@"btn_cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)refreshLocalizedUI {
    [_langBtn setTitle:[DCLoc shared].languageCode.uppercaseString forState:UIControlStateNormal];
    [_exportBtn setTitle:DCL(@"btn_export") forState:UIControlStateNormal];
    NSArray<NSString *> *tabKeys = @[@"tab_dashboard", @"tab_hardware", @"tab_system", @"tab_battery",
                                     @"tab_network", @"tab_processes", @"tab_sensors", @"tab_jailbreak", @"tab_tools"];
    for (NSInteger i = 0; i < (NSInteger)_tabButtons.count; i++) {
        [_tabButtons[i] setTitle:DCL(tabKeys[i]) forState:UIControlStateNormal];
    }
    _procSearchBar.placeholder = DCL(@"search_proc");
    [_procSortControl setTitle:DCL(@"sort_ram") forSegmentAtIndex:0];
    [_procSortControl setTitle:DCL(@"sort_cpu") forSegmentAtIndex:1];
    [_procSortControl setTitle:DCL(@"sort_pid") forSegmentAtIndex:2];
    [_procSortControl setTitle:DCL(@"sort_name") forSegmentAtIndex:3];
    [_procPauseBtn setTitle:(_procPaused ? DCL(@"btn_resume") : DCL(@"btn_pause")) forState:UIControlStateNormal];
    if (_currentTab != DCTabProcesses) [self rebuildCurrentScrollTab];
}

- (void)buildContentContainers {
    _contentContainer = [[UIView alloc] initWithFrame:CGRectZero];
    _contentContainer.backgroundColor = DC_BG;
    [self.view addSubview:_contentContainer];

    _scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scrollView.backgroundColor = DC_BG;
    _scrollView.alwaysBounceVertical = YES;
    [_contentContainer addSubview:_scrollView];

    _scrollContent = [[UIView alloc] initWithFrame:CGRectZero];
    [_scrollView addSubview:_scrollContent];

    _cpuChart = [[DCLineChartView alloc] initWithFrame:CGRectZero];
    _cpuChart.lineColor = DC_ACCENT;
    _cpuChart.maxValue = 100.0;

    _ramChart = [[DCLineChartView alloc] initWithFrame:CGRectZero];
    _ramChart.lineColor = DC_PURPLE;
    _ramChart.maxValue = 100.0;

    _netChart = [[DCLineChartView alloc] initWithFrame:CGRectZero];
    _netChart.lineColor = DC_GREEN;
    _netChart.secondaryLineColor = DC_AMBER;
    _netChart.autoScale = YES;

    _netTabChart = [[DCLineChartView alloc] initWithFrame:CGRectZero];
    _netTabChart.lineColor = DC_GREEN;
    _netTabChart.secondaryLineColor = DC_AMBER;
    _netTabChart.autoScale = YES;

    _batChart = [[DCLineChartView alloc] initWithFrame:CGRectZero];
    _batChart.lineColor = DC_GREEN;
    _batChart.maxValue = 4500.0;

    [self buildProcessUI];
}

- (void)buildProcessUI {
    _procContainer = [[UIView alloc] initWithFrame:CGRectZero];
    _procContainer.backgroundColor = DC_BG;
    _procContainer.hidden = YES;
    [_contentContainer addSubview:_procContainer];

    _procSearchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    _procSearchBar.placeholder = @"Szukaj procesu, PID lub użytkownika...";
    _procSearchBar.barStyle = UIBarStyleBlack;
    _procSearchBar.searchBarStyle = UISearchBarStyleMinimal;
    _procSearchBar.tintColor = DC_ACCENT;
    _procSearchBar.delegate = self;
    // Ensure crisp light text color on iOS 8 minimal search bar
    UITextField *sf = [_procSearchBar valueForKey:@"_searchField"];
    if ([sf isKindOfClass:[UITextField class]]) {
        sf.textColor = DC_TEXT;
    }
    [_procContainer addSubview:_procSearchBar];

    _procSortControl = [[UISegmentedControl alloc] initWithItems:@[@"Pamięć", @"CPU %", @"PID", @"Nazwa"]];
    _procSortControl.selectedSegmentIndex = 0;
    _procSortControl.tintColor = DC_ACCENT;
    [_procSortControl addTarget:self action:@selector(procSortChanged) forControlEvents:UIControlEventValueChanged];
    [_procContainer addSubview:_procSortControl];

    _procPauseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _procPauseBtn.backgroundColor = DC_CARD;
    _procPauseBtn.layer.cornerRadius = 6;
    _procPauseBtn.layer.borderWidth = 1;
    _procPauseBtn.layer.borderColor = DC_BORDER.CGColor;
    [_procPauseBtn setTitle:@"Pauza" forState:UIControlStateNormal];
    [_procPauseBtn setTitleColor:DC_AMBER forState:UIControlStateNormal];
    _procPauseBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_procPauseBtn addTarget:self action:@selector(toggleProcPause) forControlEvents:UIControlEventTouchUpInside];
    [_procContainer addSubview:_procPauseBtn];

    _procSummaryLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _procSummaryLabel.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    _procSummaryLabel.textColor = DC_SUBTEXT;
    [_procContainer addSubview:_procSummaryLabel];

    _procTableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _procTableView.backgroundColor = DC_BG;
    _procTableView.separatorColor = DCRGBA(46, 58, 78, 0.5);
    _procTableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _procTableView.dataSource = self;
    _procTableView.delegate = self;
    _procTableView.rowHeight = 56;
    [_procContainer addSubview:_procTableView];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat topPad = [self topSafeInset];
    BOOL compact = (w < 600.0);

    CGFloat hdrH = topPad + 44.0;
    _headerView.frame = CGRectMake(0, 0, w, hdrH);
    UILabel *titleLbl = (UILabel *)[_headerView viewWithTag:9000];
    titleLbl.frame = CGRectMake(16, topPad + 6, 114, 28);

    CGFloat expW = compact ? 74.0 : 108.0;
    _exportBtn.frame = CGRectMake(w - expW - 12, topPad + 6, expW, 30);
    _langBtn.frame = CGRectMake(w - expW - 58, topPad + 6, 40, 30);

    CGFloat subX = 132;
    CGFloat subW = (w - expW - 66) - subX;
    _headerSubtitle.hidden = (subW < 80);
    _headerSubtitle.frame = CGRectMake(subX, topPad + 11, MAX(0, subW), 20);

    _tabBarView.frame = CGRectMake(0, hdrH, w, 44);
    CGFloat tabW = compact ? 92.0 : (w / (CGFloat)_tabButtons.count);
    CGFloat totalTabW = tabW * _tabButtons.count;
    _tabBarView.contentSize = CGSizeMake(totalTabW, 44);
    UIView *sep = [_tabBarView viewWithTag:9002];
    sep.frame = CGRectMake(0, 43, MAX(w, totalTabW), 1);

    for (NSInteger i = 0; i < (NSInteger)_tabButtons.count; i++) {
        _tabButtons[i].frame = CGRectMake(i * tabW, 0, tabW, 41);
    }
    _tabIndicator.frame = CGRectMake(_currentTab * tabW + 8, 41, tabW - 16, 3);

    CGFloat contentY = hdrH + 44.0;
    _contentContainer.frame = CGRectMake(0, contentY, w, h - contentY);
    _scrollView.frame = _contentContainer.bounds;

    _procContainer.frame = _contentContainer.bounds;
    CGFloat pw = _procContainer.bounds.size.width;
    CGFloat ph = _procContainer.bounds.size.height;
    if (compact) {
        _procSearchBar.frame = CGRectMake(8, 4, pw - 16, 38);
        _procSortControl.frame = CGRectMake(12, 46, pw - 102, 30);
        _procPauseBtn.frame = CGRectMake(pw - 82, 46, 70, 30);
        _procSummaryLabel.frame = CGRectMake(12, 80, pw - 24, 18);
        _procTableView.frame = CGRectMake(0, 102, pw, ph - 102);
    } else {
        _procSearchBar.frame = CGRectMake(10, 6, MAX(180, pw - 360), 40);
        _procSortControl.frame = CGRectMake(pw - 344, 11, 244, 30);
        _procPauseBtn.frame = CGRectMake(pw - 92, 11, 78, 30);
        _procSummaryLabel.frame = CGRectMake(16, 48, pw - 32, 20);
        _procTableView.frame = CGRectMake(0, 72, pw, ph - 72);
    }

    if (fabs(w - _lastLayoutWidth) > 1.0) {
        _lastLayoutWidth = w;
        if (_currentTab != DCTabProcesses) {
            [self rebuildCurrentScrollTab];
        }
    }
}

#pragma mark - Tab Switching

- (void)tabTapped:(UIButton *)sender {
    [self switchToTab:(DCTab)sender.tag];
}

- (void)switchToTab:(DCTab)tab {
    if (_currentTab == DCTabSensors && tab != DCTabSensors) {
        [self stopSensors];
    }
    _currentTab = tab;

    for (NSInteger i = 0; i < _tabButtons.count; i++) {
        BOOL active = (i == tab);
        [_tabButtons[i] setTitleColor:(active ? DC_ACCENT : DC_SUBTEXT) forState:UIControlStateNormal];
    }
    CGFloat w = self.view.bounds.size.width;
    BOOL compact = (w < 600.0);
    CGFloat tabW = compact ? 92.0 : (w / (CGFloat)_tabButtons.count);
    [UIView animateWithDuration:0.18 animations:^{
        self.tabIndicator.frame = CGRectMake(tab * tabW + 8, 41, tabW - 16, 3);
    }];
    if (compact) {
        [_tabBarView scrollRectToVisible:CGRectMake(tab * tabW, 0, tabW, 44) animated:YES];
    }

    if (tab == DCTabProcesses) {
        _scrollView.hidden = YES;
        _procContainer.hidden = NO;
        [self refreshProcesses];
    } else {
        [_procSearchBar resignFirstResponder];
        _procContainer.hidden = YES;
        _scrollView.hidden = NO;
        [_scrollView setContentOffset:CGPointZero animated:NO];
        [self rebuildCurrentScrollTab];
        if (tab == DCTabSensors) [self startSensors];
    }
}

- (void)rebuildCurrentScrollTab {
    for (UIView *sub in _scrollContent.subviews) [sub removeFromSuperview];

    CGFloat w = self.view.bounds.size.width;
    if (w < 100) w = 768;

    switch (_currentTab) {
        case DCTabDashboard: [self buildDashboardWithWidth:w]; break;
        case DCTabHardware:  [self buildHardwareWithWidth:w]; break;
        case DCTabSystem:    [self buildSystemWithWidth:w]; break;
        case DCTabBattery:   [self buildBatteryWithWidth:w]; break;
        case DCTabNetwork:   [self buildNetworkWithWidth:w]; break;
        case DCTabSensors:   [self buildSensorsWithWidth:w]; break;
        case DCTabJailbreak: [self buildJailbreakWithWidth:w]; break;
        case DCTabTools:     [self buildToolsWithWidth:w]; break;
        default: break;
    }
}

#pragma mark - Card Helpers

- (UIView *)createCardWithTitle:(NSString *)title accent:(UIColor *)accent frame:(CGRect)frame {
    UIView *card = [[UIView alloc] initWithFrame:frame];
    card.backgroundColor = DC_CARD;
    card.layer.cornerRadius = 12;
    card.layer.borderColor = DC_BORDER.CGColor;
    card.layer.borderWidth = 1;

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(14, 15, 8, 8)];
    dot.backgroundColor = accent ?: DC_ACCENT;
    dot.layer.cornerRadius = 4;
    [card addSubview:dot];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(30, 10, frame.size.width - 44, 20)];
    hdr.text = title.uppercaseString;
    hdr.font = [UIFont boldSystemFontOfSize:12];
    hdr.textColor = accent ?: DC_ACCENT;
    [card addSubview:hdr];

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(14, 34, frame.size.width - 28, 1)];
    line.backgroundColor = DCRGBA(46, 58, 78, 0.7);
    [card addSubview:line];

    return card;
}

- (UIView *)createKeyValueCardWithTitle:(NSString *)title accent:(UIColor *)accent rows:(NSArray<NSArray<NSString *> *> *)rows width:(CGFloat)width originY:(CGFloat)y {
    CGFloat rowH = 30.0;
    CGFloat cardH = 44.0 + rows.count * rowH + 8.0;
    UIView *card = [self createCardWithTitle:title accent:accent frame:CGRectMake(16, y, width - 32, cardH)];
    CGFloat innerW = width - 32;

    for (NSUInteger i = 0; i < rows.count; i++) {
        NSArray *pair = rows[i];
        CGFloat ry = 42.0 + i * rowH;

        UILabel *k = [[UILabel alloc] initWithFrame:CGRectMake(16, ry, innerW * 0.40, rowH)];
        k.text = pair[0];
        k.font = [UIFont systemFontOfSize:13];
        k.textColor = DC_SUBTEXT;
        k.adjustsFontSizeToFitWidth = YES;
        k.minimumScaleFactor = 0.8;
        [card addSubview:k];

        UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake(16 + innerW * 0.40, ry, innerW * 0.60 - 32, rowH)];
        v.text = pair.count > 1 ? pair[1] : @"—";
        v.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
        v.textColor = DC_TEXT;
        v.textAlignment = NSTextAlignmentRight;
        v.adjustsFontSizeToFitWidth = YES;
        v.minimumScaleFactor = 0.7;
        [card addSubview:v];

        if (i + 1 < rows.count) {
            UIView *div = [[UIView alloc] initWithFrame:CGRectMake(16, ry + rowH - 1, innerW - 32, 0.5)];
            div.backgroundColor = DCRGBA(46, 58, 78, 0.45);
            [card addSubview:div];
        }
    }
    return card;
}

#pragma mark - TAB 0: DASHBOARD

- (void)buildDashboardWithWidth:(CGFloat)w {
    CGFloat pad = 16, gap = 14;
    BOOL singleCol = (w < 600.0);
    CGFloat colW = singleCol ? (w - pad * 2) : ((w - pad * 2 - gap) / 2.0);
    CGFloat x0 = pad;
    CGFloat x1 = singleCol ? pad : (pad + colW + gap);

    CGFloat r1H = 225;
    CGFloat yCpu = pad;
    CGFloat yRam = singleCol ? (yCpu + r1H + gap) : yCpu;
    UIView *cpuCard = [self createCardWithTitle:DCL(@"card_cpu") accent:DC_ACCENT frame:CGRectMake(x0, yCpu, colW, r1H)];
    [_scrollContent addSubview:cpuCard];

    _dashCpuBig = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, 140, 34)];
    _dashCpuBig.font = [UIFont boldSystemFontOfSize:28];
    _dashCpuBig.textColor = DC_TEXT;
    [cpuCard addSubview:_dashCpuBig];

    _dashCpuSub = [[UILabel alloc] initWithFrame:CGRectMake(140, 42, colW - 156, 32)];
    _dashCpuSub.font = [UIFont systemFontOfSize:12];
    _dashCpuSub.textColor = DC_SUBTEXT;
    _dashCpuSub.numberOfLines = 2;
    _dashCpuSub.textAlignment = NSTextAlignmentRight;
    [cpuCard addSubview:_dashCpuSub];

    [_dashCoreBars removeAllObjects];
    [_dashCoreLabels removeAllObjects];
    NSInteger ncpu = MAX(1, [[[SysProbe shared] cpuStaticInfo][@"ncpu"] integerValue]);
    CGFloat coreY = 80;
    for (NSInteger i = 0; i < MIN(ncpu, 4); i++) {
        UILabel *cl = [[UILabel alloc] initWithFrame:CGRectMake(16, coreY, 92, 16)];
        cl.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
        cl.textColor = DC_SUBTEXT;
        cl.text = [NSString stringWithFormat:@"Rdzeń %ld: 0%%", (long)(i + 1)];
        [cpuCard addSubview:cl];
        [_dashCoreLabels addObject:cl];

        DCProgressBarView *bar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(112, coreY + 4, colW - 128, 8)];
        bar.barColor = DC_ACCENT;
        [cpuCard addSubview:bar];
        [_dashCoreBars addObject:bar];
        coreY += 20;
    }

    _cpuChart.frame = CGRectMake(14, coreY + 6, colW - 28, r1H - coreY - 18);
    [cpuCard addSubview:_cpuChart];

    UIView *ramCard = [self createCardWithTitle:DCL(@"card_ram") accent:DC_PURPLE frame:CGRectMake(x1, yRam, colW, r1H)];
    [_scrollContent addSubview:ramCard];

    _dashRamBig = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, 170, 34)];
    _dashRamBig.font = [UIFont boldSystemFontOfSize:28];
    _dashRamBig.textColor = DC_TEXT;
    [ramCard addSubview:_dashRamBig];

    _dashRamSub = [[UILabel alloc] initWithFrame:CGRectMake(16, 76, colW - 32, 34)];
    _dashRamSub.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
    _dashRamSub.textColor = DC_SUBTEXT;
    _dashRamSub.numberOfLines = 2;
    [ramCard addSubview:_dashRamSub];

    _dashRamBar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(16, 114, colW - 32, 10)];
    _dashRamBar.barColor = DC_PURPLE;
    [ramCard addSubview:_dashRamBar];

    _ramChart.frame = CGRectMake(14, 134, colW - 28, r1H - 146);
    [ramCard addSubview:_ramChart];

    CGFloat r2Y = yRam + r1H + gap;
    CGFloat r2H = 190;
    CGFloat yNet = singleCol ? (r2Y + r2H + gap) : r2Y;
    UIView *batCard = [self createCardWithTitle:DCL(@"card_battery") accent:DC_GREEN frame:CGRectMake(x0, r2Y, colW, r2H)];
    [_scrollContent addSubview:batCard];

    _dashBatBig = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, colW - 32, 34)];
    _dashBatBig.font = [UIFont boldSystemFontOfSize:25];
    _dashBatBig.textColor = DC_GREEN;
    [batCard addSubview:_dashBatBig];

    _dashBatBar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(16, 82, colW - 32, 10)];
    _dashBatBar.barColor = DC_GREEN;
    [batCard addSubview:_dashBatBar];

    _dashBatSub = [[UILabel alloc] initWithFrame:CGRectMake(16, 98, colW - 32, 82)];
    _dashBatSub.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    _dashBatSub.textColor = DC_SUBTEXT;
    _dashBatSub.numberOfLines = 4;
    [batCard addSubview:_dashBatSub];

    UIView *netCard = [self createCardWithTitle:DCL(@"card_network") accent:DC_AMBER frame:CGRectMake(x1, yNet, colW, r2H)];
    [_scrollContent addSubview:netCard];

    _dashNetBig = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, colW - 32, 24)];
    _dashNetBig.font = [UIFont boldSystemFontOfSize:15];
    _dashNetBig.textColor = DC_TEXT;
    [netCard addSubview:_dashNetBig];

    _dashNetSub = [[UILabel alloc] initWithFrame:CGRectMake(16, 66, colW - 32, 34)];
    _dashNetSub.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
    _dashNetSub.textColor = DC_SUBTEXT;
    _dashNetSub.numberOfLines = 2;
    [netCard addSubview:_dashNetSub];

    _netChart.frame = CGRectMake(14, 106, colW - 28, r2H - 118);
    [netCard addSubview:_netChart];

    CGFloat r3Y = yNet + r2H + gap;
    CGFloat r3H = 156;
    CGFloat ySys = singleCol ? (r3Y + r3H + gap) : r3Y;
    UIView *stoCard = [self createCardWithTitle:DCL(@"card_storage") accent:DC_ACCENT frame:CGRectMake(x0, r3Y, colW, r3H)];
    [_scrollContent addSubview:stoCard];

    _dashStorageBar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(16, 46, colW - 32, 12)];
    _dashStorageBar.barColor = DC_ACCENT;
    [stoCard addSubview:_dashStorageBar];

    _dashStorageText = [[UILabel alloc] initWithFrame:CGRectMake(16, 66, colW - 32, 80)];
    _dashStorageText.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    _dashStorageText.textColor = DC_TEXT;
    _dashStorageText.numberOfLines = 4;
    [stoCard addSubview:_dashStorageText];

    UIView *sysCard = [self createCardWithTitle:DCL(@"card_sys_therm") accent:DC_RED frame:CGRectMake(x1, ySys, colW, r3H)];
    [_scrollContent addSubview:sysCard];

    _dashSysText = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, colW - 32, 104)];
    _dashSysText.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    _dashSysText.textColor = DC_TEXT;
    _dashSysText.numberOfLines = 6;
    [sysCard addSubview:_dashSysText];

    CGFloat totalH = ySys + r3H + pad;
    _scrollContent.frame = CGRectMake(0, 0, w, totalH);
    _scrollView.contentSize = CGSizeMake(w, totalH);

    [self updateDashboardLive];
}

- (void)updateDashboardLive {
    NSDictionary *cpu = [[SysProbe shared] sampleCPU];
    double cpuTot = [cpu[@"total"] doubleValue];
    _dashCpuBig.text = [NSString stringWithFormat:@"%.1f%%", cpuTot];
    _dashCpuSub.text = [NSString stringWithFormat:@"User: %.1f%%  Sys: %.1f%%\nIdle: %.1f%%",
                        [cpu[@"user"] doubleValue], [cpu[@"sys"] doubleValue], [cpu[@"idle"] doubleValue]];
    [_cpuChart pushValue:cpuTot];

    NSArray<NSNumber *> *cores = cpu[@"perCore"];
    for (NSUInteger i = 0; i < MIN(cores.count, _dashCoreBars.count); i++) {
        double p = cores[i].doubleValue;
        _dashCoreLabels[i].text = [NSString stringWithFormat:@"Rdzeń %lu: %3.0f%%", (unsigned long)(i + 1), p];
        _dashCoreBars[i].progress = (CGFloat)(p / 100.0);
        _dashCoreBars[i].barColor = (p > 85 ? DC_RED : (p > 60 ? DC_AMBER : DC_ACCENT));
    }

    NSDictionary *mem = [[SysProbe shared] memoryInfo];
    double ramPct = [mem[@"usedPercent"] doubleValue];
    _dashRamBig.text = [NSString stringWithFormat:@"%.1f%%", ramPct];
    _dashRamSub.text = [NSString stringWithFormat:@"Użyto: %@ / %@\nWired: %@  Active: %@  Free: %@",
                        [SysProbe formatBytes:[mem[@"used"] unsignedLongLongValue]],
                        [SysProbe formatBytes:[mem[@"total"] unsignedLongLongValue]],
                        [SysProbe formatBytes:[mem[@"wired"] unsignedLongLongValue]],
                        [SysProbe formatBytes:[mem[@"active"] unsignedLongLongValue]],
                        [SysProbe formatBytes:[mem[@"free"] unsignedLongLongValue]]];
    _dashRamBar.progress = (CGFloat)(ramPct / 100.0);
    _dashRamBar.barColor = (ramPct > 85 ? DC_RED : (ramPct > 70 ? DC_AMBER : DC_PURPLE));
    [_ramChart pushValue:ramPct];

    NSDictionary *bat = [[SysProbe shared] batteryInfo];
    double batPct = [bat[@"levelPercent"] doubleValue];
    _dashBatBig.text = [NSString stringWithFormat:@"%.0f%%  %@", MAX(0, batPct), bat[@"state"] ?: @""];
    _dashBatBar.progress = (CGFloat)(MAX(0, batPct) / 100.0);
    _dashBatBar.barColor = (batPct < 20 ? DC_RED : (batPct < 40 ? DC_AMBER : DC_GREEN));
    NSString *voltStr = bat[@"voltageMv"] ? [NSString stringWithFormat:@"%@ mV", bat[@"voltageMv"]] : @"—";
    NSString *ampStr  = bat[@"amperageMa"] ? [NSString stringWithFormat:@"%@ mA", bat[@"amperageMa"]] : @"—";
    NSString *tempStr = bat[@"temperatureC"] ? [NSString stringWithFormat:@"%.1f°C", [bat[@"temperatureC"] doubleValue]] : @"—";
    NSString *cycStr  = bat[@"cycleCount"] ? [NSString stringWithFormat:@"%@", bat[@"cycleCount"]] : @"—";
    NSString *hlthStr = bat[@"healthPercent"] ? [NSString stringWithFormat:@"%.1f%%", [bat[@"healthPercent"] doubleValue]] : @"—";
    _dashBatSub.text = [NSString stringWithFormat:@"Napięcie: %-9s  Prąd: %@\nTemp: %-13s  Cykle: %@\nKondycja: %@  (IOKit: %@)",
                        voltStr.UTF8String, ampStr, tempStr.UTF8String, cycStr, hlthStr,
                        [bat[@"iokitAvailable"] boolValue] ? @"OK" : @"Podstawowy"];

    NSDictionary *net = [[SysProbe shared] sampleNetworkThroughput];
    NSDictionary *wifi = [[SysProbe shared] wifiInfo];
    double rx = [net[@"rxRate"] doubleValue];
    double tx = [net[@"txRate"] doubleValue];
    [_netChart pushValue:rx secondaryValue:tx];
    [_netTabChart pushValue:rx secondaryValue:tx];
    _dashNetBig.text = [NSString stringWithFormat:@"↓ %@/s   ↑ %@/s",
                        [SysProbe formatBytes:(uint64_t)rx], [SysProbe formatBytes:(uint64_t)tx]];
    NSString *ipStr = @"Brak IP";
    for (DCNetInterfaceInfo *ni in [[SysProbe shared] networkInterfaces]) {
        if (ni.ipv4.length > 0 && ![ni.name hasPrefix:@"lo"]) {
            ipStr = [NSString stringWithFormat:@"%@ (%@)", ni.ipv4, ni.name];
            break;
        }
    }
    _dashNetSub.text = [NSString stringWithFormat:@"Wi-Fi: %@   IP: %@\nSuma: ↓ %@   ↑ %@",
                        wifi[@"ssid"] ?: @"—", ipStr,
                        [SysProbe formatBytes:[net[@"totalRx"] unsignedLongLongValue]],
                        [SysProbe formatBytes:[net[@"totalTx"] unsignedLongLongValue]]];

    NSArray<NSDictionary *> *mounts = [[SysProbe shared] storageMounts];
    NSMutableString *stoStr = [NSMutableString string];
    double mainPct = 0;
    for (NSDictionary *m in mounts) {
        NSString *mp = m[@"mountPoint"];
        if ([mp isEqualToString:@"/"] || [mp isEqualToString:@"/private/var"]) {
            if ([mp isEqualToString:@"/private/var"]) mainPct = [m[@"usedPercent"] doubleValue];
            [stoStr appendFormat:@"%@  %@ / %@ (%.0f%%)\nWolne: %@\n",
             mp,
             [SysProbe formatBytes:[m[@"used"] unsignedLongLongValue]],
             [SysProbe formatBytes:[m[@"total"] unsignedLongLongValue]],
             [m[@"usedPercent"] doubleValue],
             [SysProbe formatBytes:[m[@"free"] unsignedLongLongValue]]];
        }
    }
    _dashStorageBar.progress = (CGFloat)(mainPct / 100.0);
    _dashStorageText.text = stoStr;

    NSArray<NSNumber *> *la = [[SysProbe shared] loadAverages];
    NSArray<NSDictionary *> *therms = [[SysProbe shared] thermalSensors];
    NSMutableString *tSummary = [NSMutableString string];
    for (NSUInteger i = 0; i < MIN(therms.count, 2); i++) {
        [tSummary appendFormat:@"%@: %.1f°C  ", therms[i][@"name"], [therms[i][@"tempC"] doubleValue]];
    }
    if (tSummary.length == 0) [tSummary appendFormat:@"Bateria: %@", tempStr];

    _dashSysText.text = [NSString stringWithFormat:@"Uptime: %@\nLoad Avg: %.2f, %.2f, %.2f\nCzujniki temp.: %lu\n%@",
                         [SysProbe formatDuration:[[SysProbe shared] uptimeSeconds]],
                         la[0].doubleValue, la[1].doubleValue, la[2].doubleValue,
                         (unsigned long)therms.count, tSummary];
}

#pragma mark - TAB 1: HARDWARE

- (void)buildHardwareWithWidth:(CGFloat)w {
    CGFloat y = 16;
    NSDictionary *cpu = [[SysProbe shared] cpuStaticInfo];
    NSDictionary *gpu = [[SysProbe shared] gpuInfo];
    NSDictionary *disp = [[SysProbe shared] displayInfo];
    NSDictionary *mem = [[SysProbe shared] memoryInfo];
    NSDictionary *aud = [[SysProbe shared] audioInfo];

    UIView *c1 = [self createKeyValueCardWithTitle:@"Procesor / SoC" accent:DC_ACCENT rows:@[
        @[@"Układ SoC", cpu[@"soc"]],
        @[@"Rdzenie i architektura", cpu[@"coresDesc"]],
        @[@"Taktowanie / Proces", [NSString stringWithFormat:@"%@  (%@)", cpu[@"clock"], cpu[@"processNode"]]],
        @[@"Rdzenie logiczne / aktywne", [NSString stringWithFormat:@"%@ / %@", cpu[@"ncpu"], cpu[@"activeCpu"]]],
        @[@"Zegar bazowy (hw.tbfrequency)", [NSString stringWithFormat:@"%.1f MHz", [cpu[@"tbFreq"] doubleValue] / 1e6]],
        @[@"Pamięć podręczna L1I / L1D", [NSString stringWithFormat:@"%@ / %@", [SysProbe formatBytes:[cpu[@"l1i"] unsignedLongLongValue]], [SysProbe formatBytes:[cpu[@"l1d"] unsignedLongLongValue]]]],
        @[@"Pamięć podręczna L2", [SysProbe formatBytes:[cpu[@"l2"] unsignedLongLongValue]]],
        @[@"Rozmiar strony / Kolejność bajtów", [NSString stringWithFormat:@"%@ B / %@", cpu[@"pageSize"], cpu[@"byteOrder"]]]
    ] width:w originY:y];
    [_scrollContent addSubview:c1];
    y += c1.frame.size.height + 14;

    UIView *c2 = [self createKeyValueCardWithTitle:@"Układ graficzny (GPU / OpenGL ES)" accent:DC_PURPLE rows:@[
        @[@"Renderer", gpu[@"renderer"]],
        @[@"Producent", gpu[@"vendor"]],
        @[@"Wersja OpenGL ES", gpu[@"version"]],
        @[@"GLSL", gpu[@"glsl"]],
        @[@"Maks. rozmiar tekstury", [NSString stringWithFormat:@"%@ × %@ px", gpu[@"maxTextureSize"], gpu[@"maxTextureSize"]]],
        @[@"Maks. Renderbuffer / Jednostki tekstur", [NSString stringWithFormat:@"%@ px / %@", gpu[@"maxRenderbufferSize"], gpu[@"maxTextureUnits"]]],
        @[@"Liczba rozszerzeń GL", [NSString stringWithFormat:@"%@", gpu[@"extensionCount"]]]
    ] width:w originY:y];
    [_scrollContent addSubview:c2];
    y += c2.frame.size.height + 14;

    UIView *c3 = [self createKeyValueCardWithTitle:@"Ekran (Display)" accent:DC_GREEN rows:@[
        @[@"Rozdzielczość natywna (piksele)", disp[@"pixelRes"]],
        @[@"Rozdzielczość logiczna (punkty)", disp[@"logicalRes"]],
        @[@"Skalowanie", disp[@"scale"]],
        @[@"Odświeżanie", disp[@"refreshRate"]],
        @[@"Jasność ekranu", [NSString stringWithFormat:@"%.0f%%", [disp[@"brightness"] doubleValue]]],
        @[@"Orientacja", disp[@"orientation"]]
    ] width:w originY:y];
    [_scrollContent addSubview:c3];
    y += c3.frame.size.height + 14;

    UIView *c4 = [self createKeyValueCardWithTitle:@"Pamięć RAM (Szczegóły VM)" accent:DC_AMBER rows:@[
        @[@"Całkowita RAM / User RAM", [NSString stringWithFormat:@"%@ / %@", [SysProbe formatBytes:[mem[@"total"] unsignedLongLongValue]], [SysProbe formatBytes:[mem[@"userMem"] unsignedLongLongValue]]]],
        @[@"Wired (Jądro)", [SysProbe formatBytes:[mem[@"wired"] unsignedLongLongValue]]],
        @[@"Active (Aktywna)", [SysProbe formatBytes:[mem[@"active"] unsignedLongLongValue]]],
        @[@"Inactive (Nieaktywna)", [SysProbe formatBytes:[mem[@"inactive"] unsignedLongLongValue]]],
        @[@"Free (Wolna)", [SysProbe formatBytes:[mem[@"free"] unsignedLongLongValue]]],
        @[@"Purgeable / Speculative", [NSString stringWithFormat:@"%@ / %@", [SysProbe formatBytes:[mem[@"purgeable"] unsignedLongLongValue]], [SysProbe formatBytes:[mem[@"speculative"] unsignedLongLongValue]]]],
        @[@"Page-ins / Page-outs", [NSString stringWithFormat:@"%@ / %@", mem[@"pageIns"], mem[@"pageOuts"]]],
        @[@"Page Faults", [NSString stringWithFormat:@"%@", mem[@"faults"]]]
    ] width:w originY:y];
    [_scrollContent addSubview:c4];
    y += c4.frame.size.height + 14;

    NSMutableArray *mntRows = [NSMutableArray array];
    for (NSDictionary *m in [[SysProbe shared] storageMounts]) {
        NSString *val = [NSString stringWithFormat:@"%@ / %@ (%.0f%%) [%@%@]",
                         [SysProbe formatBytes:[m[@"used"] unsignedLongLongValue]],
                         [SysProbe formatBytes:[m[@"total"] unsignedLongLongValue]],
                         [m[@"usedPercent"] doubleValue],
                         m[@"fsType"],
                         [m[@"readOnly"] boolValue] ? @", RO" : @", RW"];
        [mntRows addObject:@[m[@"mountPoint"], val]];
    }
    UIView *c5 = [self createKeyValueCardWithTitle:@"Systemy plików i partycje" accent:DC_ACCENT rows:mntRows width:w originY:y];
    [_scrollContent addSubview:c5];
    y += c5.frame.size.height + 14;

    UIView *c6 = [self createKeyValueCardWithTitle:@"Dźwięk (Audio)" accent:DC_GREEN rows:@[
        @[@"Wyjścia audio", aud[@"outputs"]],
        @[@"Wejścia audio", aud[@"inputs"]],
        @[@"Głośność wyjściowa", [NSString stringWithFormat:@"%.0f%%", [aud[@"outputVolume"] doubleValue]]],
        @[@"Częstotliwość próbkowania", [NSString stringWithFormat:@"%.0f Hz", [aud[@"sampleRate"] doubleValue]]],
        @[@"Bufor I/O", [NSString stringWithFormat:@"%.2f ms", [aud[@"ioBufferMs"] doubleValue]]]
    ] width:w originY:y];
    [_scrollContent addSubview:c6];
    y += c6.frame.size.height + 20;

    _scrollContent.frame = CGRectMake(0, 0, w, y);
    _scrollView.contentSize = CGSizeMake(w, y);
}

#pragma mark - TAB 2: SYSTEM + SYSCTL + CRASH LOGS

- (void)buildSystemWithWidth:(CGFloat)w {
    CGFloat y = 16;
    NSDictionary *sys = [[SysProbe shared] systemInfo];

    UIView *c1 = [self createKeyValueCardWithTitle:@"Urządzenie i system operacyjny" accent:DC_ACCENT rows:@[
        @[@"Nazwa urządzenia", sys[@"deviceName"]],
        @[@"Model marketingowy", sys[@"marketingModel"]],
        @[@"Identyfikator (hw.machine)", sys[@"machine"]],
        @[@"Model sprzętowy (hw.model)", sys[@"hwModel"]],
        @[@"System operacyjny", [NSString stringWithFormat:@"%@ %@", sys[@"osName"], sys[@"osVersion"]]],
        @[@"Kompilacja (Build)", sys[@"osBuild"]],
        @[@"Czas pracy (Uptime)", sys[@"uptime"]],
        @[@"Czas uruchomienia (Boot)", sys[@"bootTime"]]
    ] width:w originY:y];
    [_scrollContent addSubview:c1];
    y += c1.frame.size.height + 14;

    UIView *c2 = [self createKeyValueCardWithTitle:@"Jądro systemu (Darwin / XNU)" accent:DC_PURPLE rows:@[
        @[@"Typ jądra", sys[@"kernelType"]],
        @[@"Wersja Darwin", sys[@"kernelRelease"]],
        @[@"Nazwa hosta", sys[@"hostname"]],
        @[@"Pełny podpis jądra", sys[@"kernelVersion"]]
    ] width:w originY:y];
    [_scrollContent addSubview:c2];
    y += c2.frame.size.height + 14;

    UIView *c3 = [self createKeyValueCardWithTitle:@"Jailbreak i środowisko aplikacji" accent:DC_AMBER rows:@[
        @[@"Status Jailbreak", sys[@"jailbreak"]],
        @[@"PID / UID / EUID aplikacji", [NSString stringWithFormat:@"PID %@  |  UID %@  |  EUID %@", sys[@"pid"], sys[@"uid"], sys[@"euid"]]],
        @[@"Język i region", sys[@"locale"]],
        @[@"Strefa czasowa", sys[@"timezone"]]
    ] width:w originY:y];
    [_scrollContent addSubview:c3];
    y += c3.frame.size.height + 14;

    UIView *c4 = [self createKeyValueCardWithTitle:@"Identyfikatory sprzętowe (MobileGestalt)" accent:DC_GREEN rows:@[
        @[@"Platforma sprzętowa", sys[@"hwPlatform"]],
        @[@"Chip ID", sys[@"chipId"]],
        @[@"Board ID", sys[@"boardId"]],
        @[@"Numer seryjny", sys[@"serial"]]
    ] width:w originY:y];
    [_scrollContent addSubview:c4];
    y += c4.frame.size.height + 14;

    // Sysctl Explorer Card + Query button (responsive 2-button split)
    UIView *sysHdr = [self createCardWithTitle:@"Eksplorator Sysctl (Parametry jądra)" accent:DC_ACCENT frame:CGRectMake(16, y, w - 32, 86)];
    [_scrollContent addSubview:sysHdr];
    CGFloat sysBtnW = (w - 32 - 32 - 14) / 2.0;
    UIButton *qBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    qBtn.frame = CGRectMake(16, 42, sysBtnW, 34);
    qBtn.backgroundColor = DC_CARD_ALT;
    qBtn.layer.cornerRadius = 7;
    qBtn.layer.borderWidth = 1;
    qBtn.layer.borderColor = DC_ACCENT.CGColor;
    [qBtn setTitle:@"Zapytaj dowolny klucz sysctl..." forState:UIControlStateNormal];
    [qBtn setTitleColor:DC_ACCENT forState:UIControlStateNormal];
    qBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [qBtn addTarget:self action:@selector(promptSysctlKey) forControlEvents:UIControlEventTouchUpInside];
    [sysHdr addSubview:qBtn];

    UIButton *logsBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    logsBtn.frame = CGRectMake(16 + sysBtnW + 14, 42, sysBtnW, 34);
    logsBtn.backgroundColor = DC_CARD_ALT;
    logsBtn.layer.cornerRadius = 7;
    logsBtn.layer.borderWidth = 1;
    logsBtn.layer.borderColor = DC_RED.CGColor;
    [logsBtn setTitle:@"Przeglądaj Crash Logi (CrashReporter)" forState:UIControlStateNormal];
    [logsBtn setTitleColor:DC_RED forState:UIControlStateNormal];
    logsBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [logsBtn addTarget:self action:@selector(showCrashLogsPicker) forControlEvents:UIControlEventTouchUpInside];
    [sysHdr addSubview:logsBtn];
    y += 100;

    NSArray *sysctlRows = [[SysProbe shared] importantSysctlValues];
    UIView *c5 = [self createKeyValueCardWithTitle:@"Kluczowe parametry sysctl" accent:DC_SUBTEXT rows:sysctlRows width:w originY:y];
    [_scrollContent addSubview:c5];
    y += c5.frame.size.height + 20;

    _scrollContent.frame = CGRectMake(0, 0, w, y);
    _scrollView.contentSize = CGSizeMake(w, y);
}

- (void)promptSysctlKey {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Zapytanie sysctl"
                                                                message:@"Wpisz nazwę klucza (np. kern.maxproc, hw.memsize, net.inet.tcp.sendspace):"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"kern.ostype";
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Sprawdź" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *key = ac.textFields.firstObject.text;
        NSString *val = [[SysProbe shared] querySysctlKey:key];
        UIAlertController *res = [UIAlertController alertControllerWithTitle:key
                                                                   message:(val ?: @"Nie znaleziono klucza lub brak dostępu.")
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [res addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:res animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Anuluj" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showCrashLogsPicker {
    NSArray<NSDictionary *> *logs = [[SysProbe shared] recentCrashLogs];
    if (logs.count == 0) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"CrashReporter"
                                                                    message:@"Brak plików crash logów w /var/mobile/Library/Logs/CrashReporter."
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Ostatnie Crash Logi"
                                                                   message:@"Wybierz plik, aby go wyświetlić:"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    for (NSUInteger i = 0; i < MIN(logs.count, 10); i++) {
        NSDictionary *item = logs[i];
        NSString *lbl = [NSString stringWithFormat:@"%@ (%@)", item[@"name"], [SysProbe formatBytes:[item[@"size"] unsignedLongLongValue]]];
        [sheet addAction:[UIAlertAction actionWithTitle:lbl style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *txt = [NSString stringWithContentsOfFile:item[@"path"] encoding:NSUTF8StringEncoding error:nil];
            if (txt.length > 50000) txt = [txt substringToIndex:50000];
            DCLogViewerViewController *vc = [[DCLogViewerViewController alloc] initWithTitle:item[@"name"] text:txt];
            [self presentViewController:vc animated:YES completion:nil];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Anuluj" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - TAB 3: BATTERY

- (void)buildBatteryWithWidth:(CGFloat)w {
    CGFloat y = 16;
    NSDictionary *bat = [[SysProbe shared] batteryInfo];

    UIView *liveCard = [self createCardWithTitle:@"Diagnostyka baterii (Live IOKit)" accent:DC_GREEN frame:CGRectMake(16, y, w - 32, 180)];
    [_scrollContent addSubview:liveCard];

    _batLiveLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, w - 64, 34)];
    _batLiveLabel.font = [UIFont boldSystemFontOfSize:21];
    _batLiveLabel.textColor = DC_GREEN;
    _batLiveLabel.adjustsFontSizeToFitWidth = YES;
    [liveCard addSubview:_batLiveLabel];

    _batChart.frame = CGRectMake(16, 84, w - 64, 82);
    [liveCard addSubview:_batChart];
    y += 194;

    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:@[@"Poziom naładowania", [NSString stringWithFormat:@"%.0f%%", MAX(0, [bat[@"levelPercent"] doubleValue])]]];
    [rows addObject:@[@"Stan baterii", bat[@"state"] ?: @"—"]];
    if (bat[@"externalConnected"]) [rows addObject:@[@"Zasilacz podłączony", [bat[@"externalConnected"] boolValue] ? @"Tak" : @"Nie"]];
    if (bat[@"voltageMv"]) [rows addObject:@[@"Napięcie ogniwa", [NSString stringWithFormat:@"%@ mV (%.3f V)", bat[@"voltageMv"], [bat[@"voltageMv"] doubleValue] / 1000.0]]];
    if (bat[@"amperageMa"]) [rows addObject:@[@"Prąd chwilowy", [NSString stringWithFormat:@"%@ mA", bat[@"amperageMa"]]]];
    if (bat[@"powerWatts"]) [rows addObject:@[@"Moc chwilowa", [NSString stringWithFormat:@"%.2f W", [bat[@"powerWatts"] doubleValue]]]];
    if (bat[@"temperatureC"]) [rows addObject:@[@"Temperatura baterii", [NSString stringWithFormat:@"%.2f °C", [bat[@"temperatureC"] doubleValue]]]];
    if (bat[@"cycleCount"]) [rows addObject:@[@"Liczba cykli ładowania", [NSString stringWithFormat:@"%@", bat[@"cycleCount"]]]];
    if (bat[@"currentCapacityMah"]) [rows addObject:@[@"Pojemność bieżąca", [NSString stringWithFormat:@"%@ mAh", bat[@"currentCapacityMah"]]]];
    if (bat[@"maxCapacityMah"]) [rows addObject:@[@"Pojemność maksymalna", [NSString stringWithFormat:@"%@ mAh", bat[@"maxCapacityMah"]]]];
    if (bat[@"designCapacityMah"]) [rows addObject:@[@"Pojemność projektowa", [NSString stringWithFormat:@"%@ mAh", bat[@"designCapacityMah"]]]];
    if (bat[@"healthPercent"]) [rows addObject:@[@"Kondycja baterii (Health)", [NSString stringWithFormat:@"%.1f%%", [bat[@"healthPercent"] doubleValue]]]];
    if (bat[@"timeRemainingMin"]) [rows addObject:@[@"Szacowany czas", [NSString stringWithFormat:@"%@ min", bat[@"timeRemainingMin"]]]];
    if (bat[@"adapterDescription"]) {
        [rows addObject:@[@"Ładowarka / Adapter", [NSString stringWithFormat:@"%@ (%@ W, %@ mA @ %@ mV)",
                                                 bat[@"adapterDescription"], bat[@"adapterWatts"], bat[@"adapterCurrent"], bat[@"adapterVoltage"]]]];
    }

    UIView *detCard = [self createKeyValueCardWithTitle:@"Parametry ogniwa (AppleSmartBattery)" accent:DC_ACCENT rows:rows width:w originY:y];
    [_scrollContent addSubview:detCard];
    y += detCard.frame.size.height + 14;

    // Raw IOKit IOPMPowerSource keys!
    NSDictionary *raw = bat[@"rawProps"];
    if ([raw isKindOfClass:[NSDictionary class]] && raw.count > 0) {
        NSArray *sortedKeys = [[raw allKeys] sortedArrayUsingSelector:@selector(compare:)];
        NSMutableArray *rawRows = [NSMutableArray array];
        for (NSString *k in sortedKeys) {
            id val = raw[k];
            if ([val isKindOfClass:[NSNumber class]] || [val isKindOfClass:[NSString class]]) {
                [rawRows addObject:@[k, [NSString stringWithFormat:@"%@", val]]];
            }
        }
        if (rawRows.count > 0) {
            UIView *rawCard = [self createKeyValueCardWithTitle:@"Surowy rejestr IOKit (IOPMPowerSource)" accent:DC_SUBTEXT rows:rawRows width:w originY:y];
            [_scrollContent addSubview:rawCard];
            y += rawCard.frame.size.height + 20;
        }
    }

    _scrollContent.frame = CGRectMake(0, 0, w, y);
    _scrollView.contentSize = CGSizeMake(w, y);

    [self updateBatteryLive];
}

- (void)updateBatteryLive {
    NSDictionary *bat = [[SysProbe shared] batteryInfo];
    double v = [bat[@"voltageMv"] doubleValue];
    if (v > 0) [_batChart pushValue:v];
    NSString *tempTxt = bat[@"temperatureC"] ? [NSString stringWithFormat:@"%.1f°C", [bat[@"temperatureC"] doubleValue]] : @"—";
    NSString *voltTxt = bat[@"voltageMv"] ? [NSString stringWithFormat:@"%.0f mV", v] : @"—";
    _batLiveLabel.text = [NSString stringWithFormat:@"%.0f%%  •  %@  •  %@  •  %@ mA  •  %@",
                          MAX(0, [bat[@"levelPercent"] doubleValue]),
                          bat[@"state"] ?: @"—",
                          voltTxt,
                          bat[@"amperageMa"] ?: @"0",
                          tempTxt];
}

#pragma mark - TAB 4: NETWORK + LIVE CHART + TCP PING

- (void)buildNetworkWithWidth:(CGFloat)w {
    CGFloat y = 16;

    // Live Throughput Card
    UIView *liveCard = [self createCardWithTitle:@"Przepustowość sieci na żywo (RX Zielony / TX Bursztynowy)" accent:DC_AMBER frame:CGRectMake(16, y, w - 32, 160)];
    [_scrollContent addSubview:liveCard];
    _netTabLiveLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, w - 64, 24)];
    _netTabLiveLabel.font = [UIFont boldSystemFontOfSize:16];
    _netTabLiveLabel.textColor = DC_TEXT;
    _netTabLiveLabel.text = @"↓ 0 B/s   ↑ 0 B/s";
    [liveCard addSubview:_netTabLiveLabel];
    _netTabChart.frame = CGRectMake(16, 70, w - 64, 76);
    [liveCard addSubview:_netTabChart];
    y += 174;

    // Ping / Latency Tool Card
    UIView *pingCard = [self createCardWithTitle:@"Test opóźnień (TCP Ping / DNS)" accent:DC_GREEN frame:CGRectMake(16, y, w - 32, 134)];
    [_scrollContent addSubview:pingCard];

    NSArray *hosts = @[@"Ping 1.1.1.1", @"Ping 8.8.8.8", @"Ping google.com", @"Własny host..."];
    CGFloat bw = (w - 32 - 32 - 36) / 4.0;
    for (NSInteger i = 0; i < 4; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(16 + i * (bw + 12), 44, bw, 36);
        b.backgroundColor = DC_CARD_ALT;
        b.layer.cornerRadius = 7;
        b.layer.borderWidth = 1;
        b.layer.borderColor = DC_GREEN.CGColor;
        [b setTitle:hosts[i] forState:UIControlStateNormal];
        [b setTitleColor:DC_GREEN forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
        b.tag = 800 + i;
        [b addTarget:self action:@selector(pingBtnTapped:) forControlEvents:UIControlEventTouchUpInside];
        [pingCard addSubview:b];
    }
    _pingResultLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 88, w - 64, 36)];
    _pingResultLabel.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    _pingResultLabel.textColor = DC_SUBTEXT;
    _pingResultLabel.numberOfLines = 2;
    _pingResultLabel.text = @"Kliknij cel powyżej, aby zmierzyć czas DNS i TCP RTT.";
    [pingCard addSubview:_pingResultLabel];
    y += 148;

    NSDictionary *wifi = [[SysProbe shared] wifiInfo];
    NSArray<NSString *> *dns = [[SysProbe shared] dnsServers];
    NSArray<DCNetInterfaceInfo *> *ifaces = [[SysProbe shared] networkInterfaces];

    UIView *wCard = [self createKeyValueCardWithTitle:@"Połączenie Wi-Fi i DNS" accent:DC_ACCENT rows:@[
        @[@"Sieć Wi-Fi (SSID)", wifi[@"ssid"] ?: @"Niepołączono / Niedostępne"],
        @[@"Punkt dostępowy (BSSID)", wifi[@"bssid"] ?: @"—"],
        @[@"Interfejs Wi-Fi", wifi[@"interface"] ?: @"en0"],
        @[@"Serwery DNS", dns.count ? [dns componentsJoinedByString:@", "] : @"—"]
    ] width:w originY:y];
    [_scrollContent addSubview:wCard];
    y += wCard.frame.size.height + 14;

    for (DCNetInterfaceInfo *ni in ifaces) {
        if (!ni.ipv4 && !ni.ipv6 && ni.rxBytes == 0 && ni.txBytes == 0) continue;
        NSMutableArray *rows = [NSMutableArray array];
        [rows addObject:@[@"Flagi / MTU", [NSString stringWithFormat:@"%@  (MTU %u)", ni.flagsString, ni.mtu]]];
        if (ni.ipv4) [rows addObject:@[@"Adres IPv4", ni.ipv4]];
        if (ni.netmask) [rows addObject:@[@"Maska podsieci", ni.netmask]];
        if (ni.broadcast) [rows addObject:@[@"Broadcast", ni.broadcast]];
        if (ni.ipv6) [rows addObject:@[@"Adres IPv6", ni.ipv6]];
        if (ni.macAddress) [rows addObject:@[@"Adres MAC", ni.macAddress]];
        [rows addObject:@[@"Odebrano (RX)", [NSString stringWithFormat:@"%@ (%llu pkt, %llu błędów)", [SysProbe formatBytes:ni.rxBytes], ni.rxPackets, ni.rxErrors]]];
        [rows addObject:@[@"Wysłano (TX)", [NSString stringWithFormat:@"%@ (%llu pkt, %llu błędów)", [SysProbe formatBytes:ni.txBytes], ni.txPackets, ni.txErrors]]];

        UIColor *acc = (ni.isUp && ni.isRunning && ni.ipv4) ? DC_GREEN : DC_SUBTEXT;
        UIView *ic = [self createKeyValueCardWithTitle:[NSString stringWithFormat:@"Interfejs: %@", ni.name] accent:acc rows:rows width:w originY:y];
        [_scrollContent addSubview:ic];
        y += ic.frame.size.height + 12;
    }

    _scrollContent.frame = CGRectMake(0, 0, w, y + 12);
    _scrollView.contentSize = CGSizeMake(w, y + 12);
}

- (void)pingBtnTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - 800;
    if (idx == 0) [self runPingHost:@"1.1.1.1" port:443];
    else if (idx == 1) [self runPingHost:@"8.8.8.8" port:53];
    else if (idx == 2) [self runPingHost:@"google.com" port:80];
    else {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Własny Ping TCP"
                                                                    message:@"Podaj adres IP lub domenę (port 80):"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"np. wp.pl lub 192.168.1.1";
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        }];
        [ac addAction:[UIAlertAction actionWithTitle:@"Testuj" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *h = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (h.length > 0) [self runPingHost:h port:80];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Anuluj" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)runPingHost:(NSString *)host port:(int)port {
    _pingResultLabel.textColor = DC_AMBER;
    _pingResultLabel.text = [NSString stringWithFormat:@"Testowanie %@:%d...", host, port];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSDictionary *res = [[SysProbe shared] tcpPingHost:host port:port timeoutSec:4.0];
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([res[@"ok"] boolValue]) {
                self.pingResultLabel.textColor = DC_GREEN;
                self.pingResultLabel.text = [NSString stringWithFormat:@"OK: %@:%d (%@)  •  DNS: %.1f ms  •  TCP RTT: %.1f ms",
                                             host, port, res[@"ip"], [res[@"dnsMs"] doubleValue], [res[@"rttMs"] doubleValue]];
            } else {
                self.pingResultLabel.textColor = DC_RED;
                self.pingResultLabel.text = [NSString stringWithFormat:@"BŁĄD (%@:%d): %@", host, port, res[@"error"]];
            }
        });
    });
}

#pragma mark - TAB 5: PROCESSES (With Root Kill & Args)

- (void)refreshProcesses {
    if (_procPaused) return;
    _allProcs = [[SysProbe shared] allProcesses];
    [self applyProcessFilterAndSort];
}

- (void)applyProcessFilterAndSort {
    NSString *q = _procSearchBar.text.lowercaseString;
    NSMutableArray<DCProcessInfo *> *arr = [NSMutableArray array];
    uint64_t totalRss = 0;
    for (DCProcessInfo *p in _allProcs) {
        totalRss += p.rssBytes;
        if (q.length == 0 ||
            [p.name.lowercaseString containsString:q] ||
            [p.user.lowercaseString containsString:q] ||
            [[NSString stringWithFormat:@"%d", p.pid] containsString:q]) {
            [arr addObject:p];
        }
    }

    NSInteger sortIdx = _procSortControl.selectedSegmentIndex;
    [arr sortUsingComparator:^NSComparisonResult(DCProcessInfo *a, DCProcessInfo *b) {
        if (sortIdx == 0) {
            if (a.rssBytes != b.rssBytes) return a.rssBytes > b.rssBytes ? NSOrderedAscending : NSOrderedDescending;
            return a.pid < b.pid ? NSOrderedAscending : NSOrderedDescending;
        } else if (sortIdx == 1) {
            if (fabs(a.cpuPercent - b.cpuPercent) > 0.01) return a.cpuPercent > b.cpuPercent ? NSOrderedAscending : NSOrderedDescending;
            return a.rssBytes > b.rssBytes ? NSOrderedAscending : NSOrderedDescending;
        } else if (sortIdx == 2) {
            return a.pid < b.pid ? NSOrderedAscending : NSOrderedDescending;
        } else {
            return [a.name localizedCaseInsensitiveCompare:b.name];
        }
    }];

    _filteredProcs = arr;
    _procSummaryLabel.text = [NSString stringWithFormat:@"Procesy: %lu (widoczne %lu)   |   Suma RSS: %@   |   EUID: %u (%@)",
                              (unsigned long)_allProcs.count, (unsigned long)_filteredProcs.count,
                              [SysProbe formatBytes:totalRss], geteuid(), geteuid() == 0 ? @"ROOT" : @"mobile"];
    [_procTableView reloadData];
}

- (void)procSortChanged { [self applyProcessFilterAndSort]; }

- (void)toggleProcPause {
    _procPaused = !_procPaused;
    [_procPauseBtn setTitle:(_procPaused ? @"Wznów" : @"Pauza") forState:UIControlStateNormal];
    [_procPauseBtn setTitleColor:(_procPaused ? DC_GREEN : DC_AMBER) forState:UIControlStateNormal];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText { [self applyProcessFilterAndSort]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return _filteredProcs.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"ProcCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = DC_BG;
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        cell.textLabel.font = [UIFont boldSystemFontOfSize:14];
        cell.textLabel.textColor = DC_TEXT;
        cell.detailTextLabel.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
        cell.detailTextLabel.textColor = DC_SUBTEXT;

        UILabel *rightLbl = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 270, 44)];
        rightLbl.tag = 501;
        rightLbl.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
        rightLbl.textAlignment = NSTextAlignmentRight;
        rightLbl.numberOfLines = 2;
        cell.accessoryView = rightLbl;
    }

    DCProcessInfo *p = _filteredProcs[indexPath.row];
    cell.textLabel.text = [NSString stringWithFormat:@"%@   (PID %d)", p.name, p.pid];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"User: %-9s | Stan: %-8s | PPID: %-4d | Wątki: %d",
                                 p.user.UTF8String, p.state.UTF8String, p.ppid, p.threadCount];

    UILabel *r = (UILabel *)cell.accessoryView;
    r.textColor = (p.cpuPercent > 15.0 ? DC_RED : (p.rssBytes > 20 * 1048576ULL ? DC_AMBER : DC_ACCENT));
    r.text = [NSString stringWithFormat:@"RSS: %@   CPU: %.1f%%\nVSZ: %@",
              [SysProbe formatBytes:p.rssBytes], p.cpuPercent, [SysProbe formatBytes:p.vszBytes]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    DCProcessInfo *p = _filteredProcs[indexPath.row];
    NSString *args = [[SysProbe shared] processArgumentsForPID:p.pid];
    NSString *msg = [NSString stringWithFormat:
                     @"PID: %d  |  PPID: %d\nUżytkownik: %@ (UID %u)\nStan: %@  |  Priorytet: %d  |  Nice: %d\nPamięć RSS: %@  |  VSZ: %@\nWątki: %d  |  CPU: %.1f%% (%.2f s)\nŚcieżka: %@%@",
                     p.pid, p.ppid, p.user, p.uid, p.state, p.priority, p.niceVal,
                     [SysProbe formatBytes:p.rssBytes], [SysProbe formatBytes:p.vszBytes],
                     p.threadCount, p.cpuPercent, p.cpuTimeNs / 1e9, p.path,
                     args ? [NSString stringWithFormat:@"\nArgumenty: %@", args] : @""];

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:p.name message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Kopiuj ścieżkę" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = p.path ?: p.name;
    }]];
    if (p.pid > 1 && p.pid != getpid()) {
        [ac addAction:[UIAlertAction actionWithTitle:@"Zakończ (SIGTERM)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [self confirmKillPID:p.pid name:p.name sig:SIGTERM];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Wymuś zabicie (SIGKILL)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [self confirmKillPID:p.pid name:p.name sig:SIGKILL];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Zamknij" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmKillPID:(pid_t)pid name:(NSString *)name sig:(int)sig {
    NSString *err = nil;
    BOOL ok = [[SysProbe shared] sendSignal:sig toPID:pid error:&err];
    NSString *title = ok ? @"Sygnał wysłany" : @"Błąd wysyłania sygnału";
    NSString *msg = ok ? [NSString stringWithFormat:@"Wysłano sygnał %d do procesu %@ (PID %d).", sig, name, pid] : err;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self refreshProcesses];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - TAB 6: SENSORS

- (void)buildSensorsWithWidth:(CGFloat)w {
    CGFloat pad = 16, gap = 14;
    BOOL singleCol = (w < 600.0);
    CGFloat colW = singleCol ? (w - pad * 2) : ((w - pad * 2 - gap) / 2.0);
    CGFloat x0 = pad, x1 = singleCol ? pad : (pad + colW + gap);
    CGFloat y = pad;

    UIView *accCard = [self createCardWithTitle:DCL(@"card_accel") accent:DC_ACCENT frame:CGRectMake(x0, y, colW, 150)];
    [_scrollContent addSubview:accCard];
    _accelLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, colW - 32, 42)];
    _accelLabel.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _accelLabel.textColor = DC_TEXT;
    _accelLabel.numberOfLines = 2;
    _accelLabel.text = @"...";
    [accCard addSubview:_accelLabel];

    _accelXBar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(16, 92, colW - 32, 8)]; _accelXBar.barColor = DC_RED; [accCard addSubview:_accelXBar];
    _accelYBar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(16, 108, colW - 32, 8)]; _accelYBar.barColor = DC_GREEN; [accCard addSubview:_accelYBar];
    _accelZBar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(16, 124, colW - 32, 8)]; _accelZBar.barColor = DC_ACCENT; [accCard addSubview:_accelZBar];

    CGFloat yGyro = singleCol ? (y + 150 + gap) : y;
    UIView *gyroCard = [self createCardWithTitle:DCL(@"card_gyro") accent:DC_PURPLE frame:CGRectMake(x1, yGyro, colW, 150)];
    [_scrollContent addSubview:gyroCard];
    _gyroLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, colW - 32, 92)];
    _gyroLabel.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _gyroLabel.textColor = DC_TEXT;
    _gyroLabel.numberOfLines = 5;
    _gyroLabel.text = _motionManager.gyroAvailable ? @"..." : @"N/A";
    [gyroCard addSubview:_gyroLabel];

    y = yGyro + 150 + gap;

    UIView *magCard = [self createCardWithTitle:DCL(@"card_mag") accent:DC_AMBER frame:CGRectMake(x0, y, colW, 130)];
    [_scrollContent addSubview:magCard];
    _magLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, colW - 32, 76)];
    _magLabel.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _magLabel.textColor = DC_TEXT;
    _magLabel.numberOfLines = 4;
    _magLabel.text = _motionManager.magnetometerAvailable ? @"..." : @"N/A";
    [magCard addSubview:_magLabel];

    CGFloat yAtt = singleCol ? (y + 130 + gap) : y;
    UIView *attCard = [self createCardWithTitle:DCL(@"card_motion") accent:DC_GREEN frame:CGRectMake(x1, yAtt, colW, 130)];
    [_scrollContent addSubview:attCard];
    _attLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, colW - 32, 76)];
    _attLabel.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _attLabel.textColor = DC_TEXT;
    _attLabel.numberOfLines = 4;
    _attLabel.text = _motionManager.deviceMotionAvailable ? @"..." : @"N/A";
    [attCard addSubview:_attLabel];

    y = yAtt + 130 + gap;

    NSUInteger thermLines = [[SysProbe shared] thermalSensors].count + 2;
    CGFloat thCardH = MAX(180.0, 52.0 + thermLines * 17.5);
    UIView *thCard = [self createCardWithTitle:@"Czujniki temperatury (IOKit HID / Bateria)" accent:DC_RED frame:CGRectMake(pad, y, w - pad * 2, thCardH)];
    [_scrollContent addSubview:thCard];
    _thermalLiveLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, w - pad * 2 - 32, thCardH - 50)];
    _thermalLiveLabel.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _thermalLiveLabel.textColor = DC_TEXT;
    _thermalLiveLabel.numberOfLines = 0;
    [thCard addSubview:_thermalLiveLabel];

    y += thCardH + gap;

    UIView *envCard = [self createCardWithTitle:@"Środowisko i ekran" accent:DC_ACCENT frame:CGRectMake(pad, y, w - pad * 2, 100)];
    [_scrollContent addSubview:envCard];
    _envLiveLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 42, w - pad * 2 - 32, 48)];
    _envLiveLabel.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _envLiveLabel.textColor = DC_TEXT;
    _envLiveLabel.numberOfLines = 2;
    [envCard addSubview:_envLiveLabel];

    y += 116;
    _scrollContent.frame = CGRectMake(0, 0, w, y);
    _scrollView.contentSize = CGSizeMake(w, y);

    [self updateThermalAndEnvSensors];
}

- (void)startSensors {
    __weak typeof(self) weakSelf = self;
    if (_motionManager.accelerometerAvailable) {
        _motionManager.accelerometerUpdateInterval = 0.1;
        [_motionManager startAccelerometerUpdatesToQueue:[NSOperationQueue mainQueue] withHandler:^(CMAccelerometerData *d, NSError *err) {
            if (!d || weakSelf.currentTab != DCTabSensors) return;
            double mag = sqrt(d.acceleration.x*d.acceleration.x + d.acceleration.y*d.acceleration.y + d.acceleration.z*d.acceleration.z);
            weakSelf.accelLabel.text = [NSString stringWithFormat:@"X: %+.3f g   Y: %+.3f g   Z: %+.3f g\nWypadkowa: %.3f g",
                                        d.acceleration.x, d.acceleration.y, d.acceleration.z, mag];
            weakSelf.accelXBar.progress = (CGFloat)((d.acceleration.x + 2.0) / 4.0);
            weakSelf.accelYBar.progress = (CGFloat)((d.acceleration.y + 2.0) / 4.0);
            weakSelf.accelZBar.progress = (CGFloat)((d.acceleration.z + 2.0) / 4.0);
        }];
    }
    if (_motionManager.gyroAvailable) {
        _motionManager.gyroUpdateInterval = 0.1;
        [_motionManager startGyroUpdatesToQueue:[NSOperationQueue mainQueue] withHandler:^(CMGyroData *d, NSError *err) {
            if (!d || weakSelf.currentTab != DCTabSensors) return;
            weakSelf.gyroLabel.text = [NSString stringWithFormat:@"X: %+.4f rad/s\nY: %+.4f rad/s\nZ: %+.4f rad/s",
                                       d.rotationRate.x, d.rotationRate.y, d.rotationRate.z];
        }];
    }
    if (_motionManager.magnetometerAvailable) {
        _motionManager.magnetometerUpdateInterval = 0.15;
        [_motionManager startMagnetometerUpdatesToQueue:[NSOperationQueue mainQueue] withHandler:^(CMMagnetometerData *d, NSError *err) {
            if (!d || weakSelf.currentTab != DCTabSensors) return;
            double mag = sqrt(d.magneticField.x*d.magneticField.x + d.magneticField.y*d.magneticField.y + d.magneticField.z*d.magneticField.z);
            weakSelf.magLabel.text = [NSString stringWithFormat:@"X: %+.1f µT   Y: %+.1f µT\nZ: %+.1f µT   Pole: %.1f µT",
                                      d.magneticField.x, d.magneticField.y, d.magneticField.z, mag];
        }];
    }
    if (_motionManager.deviceMotionAvailable) {
        _motionManager.deviceMotionUpdateInterval = 0.1;
        [_motionManager startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue] withHandler:^(CMDeviceMotion *m, NSError *err) {
            if (!m || weakSelf.currentTab != DCTabSensors) return;
            double rad2deg = 180.0 / M_PI;
            weakSelf.attLabel.text = [NSString stringWithFormat:@"Pitch: %+.1f°   Roll: %+.1f°\nYaw:   %+.1f°   Grawitacja Z: %+.2f",
                                      m.attitude.pitch * rad2deg, m.attitude.roll * rad2deg,
                                      m.attitude.yaw * rad2deg, m.gravity.z];
        }];
    }
}

- (void)stopSensors {
    [_motionManager stopAccelerometerUpdates];
    [_motionManager stopGyroUpdates];
    [_motionManager stopMagnetometerUpdates];
    [_motionManager stopDeviceMotionUpdates];
}

- (void)updateThermalAndEnvSensors {
    NSArray<NSDictionary *> *therms = [[SysProbe shared] thermalSensors];
    NSDictionary *bat = [[SysProbe shared] batteryInfo];
    NSMutableString *s = [NSMutableString string];
    if (bat[@"temperatureC"]) {
        [s appendFormat:@"• Bateria (Gas Gauge): %.2f °C\n", [bat[@"temperatureC"] doubleValue]];
    }
    for (NSDictionary *t in therms) {
        [s appendFormat:@"• %-24s  %.2f °C\n", [t[@"name"] UTF8String], [t[@"tempC"] doubleValue]];
    }
    if (s.length == 0) [s appendString:@"Brak dodatkowych czujników HID."];
    _thermalLiveLabel.text = s;

    NSDictionary *disp = [[SysProbe shared] displayInfo];
    _envLiveLabel.text = [NSString stringWithFormat:@"Jasność ekranu: %.0f%%   |   Orientacja: %@\nEkrany: %@",
                          [disp[@"brightness"] doubleValue], disp[@"orientation"], disp[@"screensCount"]];
}

#pragma mark - TAB 7: JAILBREAK (ROOT TOOLS, TWEAKS, DPKG, NVRAM, DAEMONS, WIFI, SHELL)

- (void)buildJailbreakWithWidth:(CGFloat)w {
    CGFloat y = 16;

    // 1. Root Power & Maintenance Control Panel (4x2 on iPad, 2x4 on iPhone)
    BOOL compact = (w < 600.0);
    NSInteger cols = compact ? 2 : 4;
    NSInteger rowsCnt = compact ? 4 : 2;
    CGFloat actCardH = 52.0 + rowsCnt * 54.0 + 6.0;
    UIView *actCard = [self createCardWithTitle:DCL(@"card_jb_actions") accent:DC_RED frame:CGRectMake(16, y, w - 32, actCardH)];
    [_scrollContent addSubview:actCard];

    NSArray *actTitles = @[
        DCL(@"btn_root_term"), DCL(@"btn_respring"), DCL(@"btn_uicache"), DCL(@"btn_ldrestart"),
        DCL(@"btn_clean"), DCL(@"btn_hosts"), DCL(@"btn_sshd"), DCL(@"btn_reboot")
    ];
    NSArray *actColors = @[
        DC_GREEN, DC_AMBER, DC_ACCENT, DC_AMBER,
        DC_PURPLE, DC_ACCENT, DC_ACCENT, DC_RED
    ];
    CGFloat bw = (w - 32 - 32 - (cols - 1) * 12) / (CGFloat)cols;
    for (NSInteger i = 0; i < 8; i++) {
        NSInteger row = i / cols, col = i % cols;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(16 + col * (bw + 12), 46 + row * 54, bw, 44);
        b.backgroundColor = DC_CARD_ALT;
        b.layer.cornerRadius = 8;
        b.layer.borderWidth = 1;
        b.layer.borderColor = [(UIColor *)actColors[i] colorWithAlphaComponent:0.65].CGColor;
        [b setTitle:actTitles[i] forState:UIControlStateNormal];
        [b setTitleColor:actColors[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.72;
        b.tag = 600 + i;
        [b addTarget:self action:@selector(jbActionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [actCard addSubview:b];
    }
    y += actCardH + 14;

    // 2. MobileSubstrate Tweaks Manager (live ON/OFF toggle like iCleaner Pro!)
    _cachedTweaks = [[SysProbe shared] substrateTweaks];
    CGFloat tweakRowH = 48.0;
    CGFloat tweakCardH = 48.0 + MAX(1, (NSInteger)_cachedTweaks.count) * tweakRowH + 8.0;
    UIView *twCard = [self createCardWithTitle:[NSString stringWithFormat:@"Tweaki MobileSubstrate (%lu) — Przełącznik WŁ/WYŁ", (unsigned long)_cachedTweaks.count]
                                        accent:DC_PURPLE
                                         frame:CGRectMake(16, y, w - 32, tweakCardH)];
    [_scrollContent addSubview:twCard];
    CGFloat twInnerW = w - 32;

    if (_cachedTweaks.count == 0) {
        UILabel *empty = [[UILabel alloc] initWithFrame:CGRectMake(16, 46, twInnerW - 32, 30)];
        empty.text = @"Brak plików .dylib w /Library/MobileSubstrate/DynamicLibraries";
        empty.font = [UIFont systemFontOfSize:13];
        empty.textColor = DC_SUBTEXT;
        [twCard addSubview:empty];
    } else {
        for (NSUInteger i = 0; i < _cachedTweaks.count; i++) {
            NSDictionary *tw = _cachedTweaks[i];
            BOOL enabled = [tw[@"enabled"] boolValue];
            CGFloat ry = 44.0 + i * tweakRowH;

            UILabel *nameLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, ry + 2, twInnerW - 140, 20)];
            nameLbl.text = [NSString stringWithFormat:@"%@  (%@)", tw[@"name"], [SysProbe formatBytes:[tw[@"size"] unsignedLongLongValue]]];
            nameLbl.font = [UIFont boldSystemFontOfSize:14];
            nameLbl.textColor = enabled ? DC_TEXT : DC_SUBTEXT;
            [twCard addSubview:nameLbl];

            UILabel *subLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, ry + 22, twInnerW - 140, 18)];
            subLbl.text = [NSString stringWithFormat:@"Cel: %@", tw[@"targets"]];
            subLbl.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
            subLbl.textColor = DC_SUBTEXT;
            [twCard addSubview:subLbl];

            UIButton *tgl = [UIButton buttonWithType:UIButtonTypeSystem];
            tgl.frame = CGRectMake(twInnerW - 114, ry + 7, 98, 32);
            tgl.backgroundColor = enabled ? DCRGBA(52, 211, 153, 0.18) : DCRGBA(248, 113, 113, 0.18);
            tgl.layer.cornerRadius = 7;
            tgl.layer.borderWidth = 1;
            tgl.layer.borderColor = (enabled ? DC_GREEN : DC_RED).CGColor;
            [tgl setTitle:(enabled ? @"WŁĄCZONY" : @"WYŁĄCZONY") forState:UIControlStateNormal];
            [tgl setTitleColor:(enabled ? DC_GREEN : DC_RED) forState:UIControlStateNormal];
            tgl.titleLabel.font = [UIFont boldSystemFontOfSize:11];
            tgl.tag = 2000 + (NSInteger)i;
            [tgl addTarget:self action:@selector(toggleTweakTapped:) forControlEvents:UIControlEventTouchUpInside];
            [twCard addSubview:tgl];

            if (i + 1 < _cachedTweaks.count) {
                UIView *div = [[UIView alloc] initWithFrame:CGRectMake(16, ry + tweakRowH - 1, twInnerW - 32, 0.5)];
                div.backgroundColor = DCRGBA(46, 58, 78, 0.45);
                [twCard addSubview:div];
            }
        }
    }
    y += tweakCardH + 14;

    // 3. NVRAM Variables
    NSArray *nvramRows = [[SysProbe shared] nvramVariables];
    if (nvramRows.count > 0) {
        UIView *nvCard = [self createKeyValueCardWithTitle:[NSString stringWithFormat:@"Zmienne NVRAM (%lu)", (unsigned long)nvramRows.count]
                                                    accent:DC_AMBER
                                                      rows:nvramRows
                                                     width:w
                                                   originY:y];
        [_scrollContent addSubview:nvCard];
        y += nvCard.frame.size.height + 14;
    }

    // 4. Saved Wi-Fi Networks (from com.apple.wifi.plist)
    NSArray<NSDictionary *> *wifis = [[SysProbe shared] savedWifiNetworks];
    if (wifis.count > 0) {
        NSMutableArray *wRows = [NSMutableArray array];
        for (NSDictionary *wn in wifis) {
            [wRows addObject:@[wn[@"ssid"], [NSString stringWithFormat:@"%@  •  %@", wn[@"security"], wn[@"lastJoined"]]]];
        }
        UIView *wfCard = [self createKeyValueCardWithTitle:[NSString stringWithFormat:@"Zapisane sieci Wi-Fi (%lu)", (unsigned long)wifis.count]
                                                    accent:DC_ACCENT
                                                      rows:wRows
                                                     width:w
                                                   originY:y];
        [_scrollContent addSubview:wfCard];
        y += wfCard.frame.size.height + 14;
    }

    // 5. Custom LaunchDaemons & APT Repositories
    NSDictionary *ld = [[SysProbe shared] launchDaemonsInfo];
    NSArray<NSString *> *customLD = ld[@"custom"];
    NSMutableArray *ldRows = [NSMutableArray array];
    [ldRows addObject:@[@"Wszystkie LaunchDaemons (Apple / Własne)",
                        [NSString stringWithFormat:@"%@ (%@ Apple, %lu niestandardowe)", ld[@"total"], ld[@"appleCount"], (unsigned long)customLD.count]]];
    for (NSString *d in customLD) {
        [ldRows addObject:@[@"Daemon JB", d]];
    }
    UIView *ldCard = [self createKeyValueCardWithTitle:@"LaunchDaemons (System & Jailbreak)" accent:DC_GREEN rows:ldRows width:w originY:y];
    [_scrollContent addSubview:ldCard];
    y += ldCard.frame.size.height + 14;

    NSArray<NSString *> *repos = [[SysProbe shared] aptRepositories];
    if (repos.count > 0) {
        NSMutableArray *rRows = [NSMutableArray array];
        for (NSUInteger i = 0; i < repos.count; i++) {
            [rRows addObject:@[[NSString stringWithFormat:@"Repo #%lu", (unsigned long)(i + 1)], repos[i]]];
        }
        UIView *rCard = [self createKeyValueCardWithTitle:[NSString stringWithFormat:@"Repozytoria Cydia / APT (%lu)", (unsigned long)repos.count]
                                                   accent:DC_ACCENT
                                                     rows:rRows
                                                    width:w
                                                  originY:y];
        [_scrollContent addSubview:rCard];
        y += rCard.frame.size.height + 14;
    }

    // 6. Installed Cydia / dpkg Packages
    if (!_cachedDpkg) _cachedDpkg = [[SysProbe shared] dpkgPackages];
    NSMutableArray *pkgRows = [NSMutableArray array];
    for (NSDictionary *pkg in _cachedDpkg) {
        [pkgRows addObject:@[
            pkg[@"name"],
            [NSString stringWithFormat:@"v%@  [%@]", pkg[@"version"], pkg[@"section"]]
        ]];
    }
    UIView *pkgCard = [self createKeyValueCardWithTitle:[NSString stringWithFormat:@"Zainstalowane pakiety Cydia / dpkg (%lu)", (unsigned long)_cachedDpkg.count]
                                                 accent:DC_PURPLE
                                                   rows:pkgRows
                                                  width:w
                                                originY:y];
    [_scrollContent addSubview:pkgCard];
    y += pkgCard.frame.size.height + 20;

    _scrollContent.frame = CGRectMake(0, 0, w, y);
    _scrollView.contentSize = CGSizeMake(w, y);
}

- (void)toggleTweakTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - 2000;
    if (idx < 0 || idx >= (NSInteger)_cachedTweaks.count) return;
    NSDictionary *tw = _cachedTweaks[idx];
    NSString *name = tw[@"name"];
    BOOL curEnabled = [tw[@"enabled"] boolValue];

    // Safety guard for critical jailbreak core tweaks!
    if (curEnabled && ([name isEqualToString:@"MobileSafety"] || [name isEqualToString:@"patcyh"] || [name isEqualToString:@"SubstrateLoader"])) {
        UIAlertController *warn = [UIAlertController alertControllerWithTitle:@"Krytyczny komponent Jailbreak!"
                                                                      message:[NSString stringWithFormat:@"Wyłączenie %@ może uszkodzić Safe Mode lub uruchamianie aplikacji. Czy na pewno chcesz kontynuować?", name]
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [warn addAction:[UIAlertAction actionWithTitle:@"Wyłącz mimo to" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [self performTweakToggle:name enable:NO];
        }]];
        [warn addAction:[UIAlertAction actionWithTitle:@"Anuluj" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:warn animated:YES completion:nil];
        return;
    }
    [self performTweakToggle:name enable:!curEnabled];
}

- (void)performTweakToggle:(NSString *)name enable:(BOOL)enable {
    NSString *err = nil;
    BOOL ok = [[SysProbe shared] toggleTweakNamed:name enable:enable error:&err];
    if (ok) {
        [self rebuildCurrentScrollTab];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:name
                                                                    message:[NSString stringWithFormat:@"Tweak został %@. Wykonaj Respring, aby zastosować zmianę.", enable ? @"WŁĄCZONY" : @"WYŁĄCZONY"]
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"Respring teraz" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                [[SysProbe shared] runRootCommand:@"/usr/bin/sbreload || /usr/bin/killall -9 SpringBoard"];
            });
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Później" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    } else {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Błąd" message:err preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)jbActionTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - 600;
    if (idx == 0) {
        [self presentViewController:[[DCShellViewController alloc] init] animated:YES completion:nil];
    } else if (idx == 1) {
        [self confirmPowerAction:@"Respring (sbreload)" msg:@"Zrestartować SpringBoard?" cmd:@"/usr/bin/sbreload || /usr/bin/killall -9 SpringBoard"];
    } else if (idx == 2) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Odświeżanie ikon (uicache)"
                                                                    message:@"Uruchamiam uicache jako mobile w tle — potrwa to ok. 10–20 sekund."
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [[SysProbe shared] runRootCommand:@"su mobile -c /usr/bin/uicache"];
        });
    } else if (idx == 3) {
        [self confirmPowerAction:@"ldrestart" msg:@"Wykonać miękki restart wszystkich daemonów (ldrestart) bez utraty jailbreaka?" cmd:@"/usr/bin/ldrestart"];
    } else if (idx == 4) {
        NSDictionary *r = [[SysProbe shared] cleanTempAndCrashLogs];
        NSString *msg = [NSString stringWithFormat:@"Usunięto %@ plików (CrashReporter + /tmp).\nZwolniono: %@",
                         r[@"removedCount"], [SysProbe formatBytes:[r[@"freedBytes"] unsignedLongLongValue]]];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Czyszczenie zakończone" message:msg preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    } else if (idx == 5) {
        NSString *txt = [[SysProbe shared] hostsFileContent];
        [self presentViewController:[[DCLogViewerViewController alloc] initWithTitle:@"/etc/hosts" text:txt] animated:YES completion:nil];
    } else if (idx == 6) {
        NSString *txt = [NSString stringWithContentsOfFile:@"/etc/ssh/sshd_config" encoding:NSUTF8StringEncoding error:nil] ?: @"Brak /etc/ssh/sshd_config";
        [self presentViewController:[[DCLogViewerViewController alloc] initWithTitle:@"/etc/ssh/sshd_config" text:txt] animated:YES completion:nil];
    } else if (idx == 7) {
        [self confirmPowerAction:@"Restart iPada (reboot)" msg:@"Czy na pewno chcesz całkowicie zrestartować iPada?" cmd:@"/sbin/reboot"];
    }
}

- (void)confirmPowerAction:(NSString *)title msg:(NSString *)msg cmd:(NSString *)cmd {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Wykonaj" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [[SysProbe shared] runRootCommand:cmd];
        });
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Anuluj" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - TAB 8: DIAGNOSTIC TOOLS, BENCHMARKS, CAMERAS & APPS

- (void)buildToolsWithWidth:(CGFloat)w {
    CGFloat y = 16;

    // 2x4 or 4x2 Grid of Interactive Diagnostic Tools & Benchmarks
    BOOL compact = (w < 600.0);
    NSInteger cols = compact ? 2 : 4;
    NSInteger rowsCnt = compact ? 4 : 2;
    CGFloat benchY = 46.0 + rowsCnt * 56.0 + 4.0;
    CGFloat testCardH = benchY + 76.0;
    UIView *testCard = [self createCardWithTitle:DCL(@"card_tests") accent:DC_ACCENT frame:CGRectMake(16, y, w - 32, testCardH)];
    [_scrollContent addSubview:testCard];

    NSArray *btnTitles = @[
        DCL(@"btn_screen_test"), DCL(@"btn_touch_test"), DCL(@"btn_audio_test"), DCL(@"btn_cam_test"),
        DCL(@"btn_bench_cpu"), DCL(@"btn_bench_ram"), DCL(@"btn_bench_nand"), DCL(@"btn_view_report")
    ];
    NSArray *btnColors = @[
        DC_ACCENT, DC_GREEN, DC_AMBER, DC_PURPLE,
        DC_RED, DC_ACCENT, DC_GREEN, DC_AMBER
    ];
    CGFloat bw = (w - 32 - 32 - (cols - 1) * 12) / (CGFloat)cols;
    for (NSInteger i = 0; i < 8; i++) {
        NSInteger row = i / cols, col = i % cols;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(16 + col * (bw + 12), 46 + row * 56, bw, 46);
        b.backgroundColor = DC_CARD_ALT;
        b.layer.cornerRadius = 8;
        b.layer.borderWidth = 1;
        b.layer.borderColor = [(UIColor *)btnColors[i] colorWithAlphaComponent:0.65].CGColor;
        [b setTitle:btnTitles[i] forState:UIControlStateNormal];
        [b setTitleColor:btnColors[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.72;
        b.tag = 700 + i;
        [b addTarget:self action:@selector(diagToolTapped:) forControlEvents:UIControlEventTouchUpInside];
        [testCard addSubview:b];
    }

    _benchResultLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, benchY, w - 64, 66)];
    _benchResultLabel.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    _benchResultLabel.textColor = DC_TEXT;
    _benchResultLabel.numberOfLines = 4;
    _benchResultLabel.text = _lastBenchSummary;
    [testCard addSubview:_benchResultLabel];
    y += testCardH + 14;

    // Cameras
    NSArray<NSDictionary *> *cams = [[SysProbe shared] cameraInfos];
    for (NSDictionary *cam in cams) {
        UIView *cc = [self createKeyValueCardWithTitle:[NSString stringWithFormat:@"Kamera: %@ (%@)", cam[@"name"], cam[@"position"]]
                                                accent:DC_GREEN
                                                  rows:@[
            @[@"Maks. rozdzielczość zdjęć", cam[@"maxPhoto"]],
            @[@"Maks. wideo / FPS", cam[@"maxVideo"]],
            @[@"Zakres ISO", cam[@"isoRange"]],
            @[@"Maks. zoom cyfrowy", [NSString stringWithFormat:@"%.1fx", [cam[@"maxZoom"] doubleValue]]],
            @[@"Autofocus / Lampa / Latarka", [NSString stringWithFormat:@"%@ / %@ / %@",
                                               [cam[@"focus"] boolValue] ? @"Tak" : @"Nie",
                                               [cam[@"hasFlash"] boolValue] ? @"Tak" : @"Nie",
                                               [cam[@"hasTorch"] boolValue] ? @"Tak" : @"Nie"]],
            @[@"Obsługiwane formaty", [NSString stringWithFormat:@"%@", cam[@"formatsCount"]]]
        ] width:w originY:y];
        [_scrollContent addSubview:cc];
        y += cc.frame.size.height + 14;
    }

    // Installed Apps
    if (!_cachedApps) _cachedApps = [[SysProbe shared] installedApps];
    NSMutableArray *appRows = [NSMutableArray array];
    for (DCAppInfo *a in _cachedApps) {
        [appRows addObject:@[
            [NSString stringWithFormat:@"%@  (%@)", a.name, a.type],
            [NSString stringWithFormat:@"%@  v%@", a.bundleId, a.version]
        ]];
    }
    UIView *ac = [self createKeyValueCardWithTitle:[NSString stringWithFormat:@"Zainstalowane aplikacje (%lu)", (unsigned long)_cachedApps.count]
                                            accent:DC_PURPLE
                                              rows:appRows
                                             width:w
                                           originY:y];
    [_scrollContent addSubview:ac];
    y += ac.frame.size.height + 20;

    _scrollContent.frame = CGRectMake(0, 0, w, y);
    _scrollView.contentSize = CGSizeMake(w, y);
}

- (void)diagToolTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - 700;
    if (idx == 0) {
        [self presentViewController:[[DCScreenTestViewController alloc] init] animated:YES completion:nil];
    } else if (idx == 1) {
        [self presentViewController:[[DCTouchTestViewController alloc] init] animated:YES completion:nil];
    } else if (idx == 2) {
        [self presentViewController:[[DCAudioMicTestViewController alloc] init] animated:YES completion:nil];
    } else if (idx == 3) {
        [self presentViewController:[[DCCameraTestViewController alloc] init] animated:YES completion:nil];
    } else if (idx == 4) {
        _benchResultLabel.textColor = DC_AMBER;
        _benchResultLabel.text = @"Trwa Benchmark CPU (liczby pierwsze + zmiennoprzecinkowe Single/Multi-Core)...";
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            NSDictionary *r = [[SysProbe shared] runCPUBenchmark];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.lastBenchSummary = [NSString stringWithFormat:
                                         @"BENCHMARK CPU (%@ rdzenie):\nSingle-Core: %@ pkt (%.0f ms)\nMulti-Core:  %@ pkt (%.0f ms)  •  Skalowanie: %.2fx",
                                         r[@"cores"], r[@"singleScore"], [r[@"singleMs"] doubleValue],
                                         r[@"multiScore"], [r[@"multiMs"] doubleValue], [r[@"scaling"] doubleValue]];
                self.benchResultLabel.textColor = DC_GREEN;
                self.benchResultLabel.text = self.lastBenchSummary;
            });
        });
    } else if (idx == 5) {
        _benchResultLabel.textColor = DC_AMBER;
        _benchResultLabel.text = @"Trwa Benchmark pamięci RAM (128 MB transfer)...";
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            NSDictionary *r = [[SysProbe shared] runMemoryBenchmark];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.lastBenchSummary = [NSString stringWithFormat:
                                         @"BENCHMARK RAM (bufor %@ MB):\nZapis sekwencyjny: %.1f MB/s\nKopiowanie memcpy: %.1f MB/s",
                                         r[@"bufferMB"], [r[@"writeMBs"] doubleValue], [r[@"copyMBs"] doubleValue]];
                self.benchResultLabel.textColor = DC_GREEN;
                self.benchResultLabel.text = self.lastBenchSummary;
            });
        });
    } else if (idx == 6) {
        _benchResultLabel.textColor = DC_AMBER;
        _benchResultLabel.text = @"Trwa Benchmark dysku NAND (16 MB zapis/odczyt bez cache)...";
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            NSDictionary *r = [[SysProbe shared] runStorageBenchmark];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (r[@"error"]) {
                    self.benchResultLabel.textColor = DC_RED;
                    self.benchResultLabel.text = [NSString stringWithFormat:@"Błąd benchmarku dysku: %@", r[@"error"]];
                } else {
                    self.lastBenchSummary = [NSString stringWithFormat:
                                             @"BENCHMARK DYSKU NAND (%@ MB, F_NOCACHE):\nZapis sekwencyjny: %.1f MB/s\nOdczyt sekwencyjny: %.1f MB/s",
                                             r[@"sizeMB"], [r[@"writeMBs"] doubleValue], [r[@"readMBs"] doubleValue]];
                    self.benchResultLabel.textColor = DC_GREEN;
                    self.benchResultLabel.text = self.lastBenchSummary;
                }
            });
        });
    } else if (idx == 7) {
        NSString *rep = [[SysProbe shared] generateFullTextReport];
        DCLogViewerViewController *vc = [[DCLogViewerViewController alloc] initWithTitle:@"Pełny Raport Diagnostyczny" text:rep];
        [self presentViewController:vc animated:YES completion:nil];
    }
}

- (void)exportReportTapped {
    NSString *report = [[SysProbe shared] generateFullTextReport];
    [UIPasteboard generalPasteboard].string = report;
    NSString *savePath = @"/var/mobile/Documents/DevCheck_Report.txt";
    [report writeToFile:savePath atomically:YES encoding:NSUTF8StringEncoding error:nil];

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Raport wyeksportowany"
                                                                message:[NSString stringWithFormat:@"Pełny raport został skopiowany do schowka oraz zapisany w:\n%@", savePath]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Podgląd" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        DCLogViewerViewController *vc = [[DCLogViewerViewController alloc] initWithTitle:@"Raport DevCheck" text:report];
        [self presentViewController:vc animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - Live Timer

- (void)onTick {
    // Pause background UI ticks while a modal diagnostic test is open
    if (self.presentedViewController != nil) return;
    switch (_currentTab) {
        case DCTabDashboard:
            [self updateDashboardLive];
            break;
        case DCTabBattery:
            [self updateBatteryLive];
            break;
        case DCTabNetwork: {
            NSDictionary *net = [[SysProbe shared] sampleNetworkThroughput];
            double rx = [net[@"rxRate"] doubleValue];
            double tx = [net[@"txRate"] doubleValue];
            [_netTabChart pushValue:rx secondaryValue:tx];
            [_netChart pushValue:rx secondaryValue:tx];
            _netTabLiveLabel.text = [NSString stringWithFormat:@"↓ %@/s   ↑ %@/s   (Razem: ↓ %@  ↑ %@)",
                                     [SysProbe formatBytes:(uint64_t)rx], [SysProbe formatBytes:(uint64_t)tx],
                                     [SysProbe formatBytes:[net[@"totalRx"] unsignedLongLongValue]],
                                     [SysProbe formatBytes:[net[@"totalTx"] unsignedLongLongValue]]];
            break;
        }
        case DCTabProcesses:
            [self refreshProcesses];
            break;
        case DCTabSensors:
            [self updateThermalAndEnvSensors];
            break;
        default:
            [[SysProbe shared] sampleCPU];
            [[SysProbe shared] sampleNetworkThroughput];
            break;
    }
}

@end
