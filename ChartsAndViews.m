#import "ChartsAndViews.h"
#import "SysProbe.h"
#import <AVFoundation/AVFoundation.h>
#import <math.h>

#pragma mark - DCLineChartView

@interface DCLineChartView ()
@property (nonatomic, strong) NSMutableArray<NSNumber *> *values;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *secValues;
@end

@implementation DCLineChartView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = DCRGBA(14, 18, 24, 0.7);
        self.layer.cornerRadius = 8.0;
        self.layer.masksToBounds = YES;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = DC_BORDER.CGColor;
        _lineColor = DC_ACCENT;
        _secondaryLineColor = DC_GREEN;
        _maxValue = 100.0;
        _maxPoints = 60;
        _values = [NSMutableArray array];
        _secValues = [NSMutableArray array];
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)pushValue:(double)value {
    [_values addObject:@(MAX(0.0, value))];
    if (_values.count > _maxPoints) [_values removeObjectAtIndex:0];
    [self setNeedsDisplay];
}

- (void)pushValue:(double)value secondaryValue:(double)secValue {
    [_values addObject:@(MAX(0.0, value))];
    [_secValues addObject:@(MAX(0.0, secValue))];
    if (_values.count > _maxPoints) [_values removeObjectAtIndex:0];
    if (_secValues.count > _maxPoints) [_secValues removeObjectAtIndex:0];
    [self setNeedsDisplay];
}

- (void)clear {
    [_values removeAllObjects];
    [_secValues removeAllObjects];
    [self setNeedsDisplay];
}

- (void)drawSeries:(NSArray<NSNumber *> *)arr color:(UIColor *)color maxVal:(double)maxVal inRect:(CGRect)rect ctx:(CGContextRef)ctx fill:(BOOL)doFill {
    if (arr.count < 2) return;
    CGFloat w = rect.size.width;
    CGFloat h = rect.size.height;
    CGFloat stepX = w / (CGFloat)MAX(1, (NSInteger)_maxPoints - 1);
    NSInteger offset = (NSInteger)_maxPoints - (NSInteger)arr.count;

    CGMutablePathRef linePath = CGPathCreateMutable();
    for (NSUInteger i = 0; i < arr.count; i++) {
        double v = arr[i].doubleValue;
        double norm = maxVal > 0 ? MIN(1.0, MAX(0.0, v / maxVal)) : 0.0;
        CGFloat x = rect.origin.x + (offset + (NSInteger)i) * stepX;
        CGFloat y = rect.origin.y + h - (CGFloat)(norm * (h - 6.0)) - 3.0;
        if (i == 0) CGPathMoveToPoint(linePath, NULL, x, y);
        else CGPathAddLineToPoint(linePath, NULL, x, y);
    }

    if (doFill) {
        CGMutablePathRef fillPath = CGPathCreateMutableCopy(linePath);
        CGFloat lastX = rect.origin.x + (offset + (NSInteger)arr.count - 1) * stepX;
        CGFloat firstX = rect.origin.x + offset * stepX;
        CGPathAddLineToPoint(fillPath, NULL, lastX, rect.origin.y + h);
        CGPathAddLineToPoint(fillPath, NULL, firstX, rect.origin.y + h);
        CGPathCloseSubpath(fillPath);

        CGContextSaveGState(ctx);
        CGContextAddPath(ctx, fillPath);
        CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.18].CGColor);
        CGContextFillPath(ctx);
        CGContextRestoreGState(ctx);
        CGPathRelease(fillPath);
    }

    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, linePath);
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetLineWidth(ctx, 2.0);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
    CGPathRelease(linePath);
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    CGContextSetStrokeColorWithColor(ctx, DCRGBA(71, 85, 105, 0.35).CGColor);
    CGContextSetLineWidth(ctx, 0.5);
    for (int i = 1; i <= 3; i++) {
        CGFloat y = rect.size.height * (i / 4.0);
        CGContextMoveToPoint(ctx, 0, y);
        CGContextAddLineToPoint(ctx, rect.size.width, y);
    }
    CGContextStrokePath(ctx);

    double peak = _maxValue;
    if (_autoScale) {
        peak = 1024.0;
        for (NSNumber *n in _values) if (n.doubleValue > peak) peak = n.doubleValue;
        for (NSNumber *n in _secValues) if (n.doubleValue > peak) peak = n.doubleValue;
        peak *= 1.15;
    }

    [self drawSeries:_values color:_lineColor maxVal:peak inRect:rect ctx:ctx fill:YES];
    if (_secValues.count > 1) {
        [self drawSeries:_secValues color:_secondaryLineColor maxVal:peak inRect:rect ctx:ctx fill:NO];
    }
}

@end

#pragma mark - DCProgressBarView

@interface DCProgressBarView ()
@property (nonatomic, strong) UIView *fillView;
@end

@implementation DCProgressBarView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _trackColor = DCRGB(38, 48, 66);
        _barColor = DC_ACCENT;
        self.backgroundColor = _trackColor;
        self.layer.cornerRadius = 4.0;
        self.layer.masksToBounds = YES;
        _fillView = [[UIView alloc] initWithFrame:CGRectZero];
        _fillView.backgroundColor = _barColor;
        _fillView.layer.cornerRadius = 4.0;
        [self addSubview:_fillView];
    }
    return self;
}

- (void)setBarColor:(UIColor *)barColor { _barColor = barColor; _fillView.backgroundColor = barColor; }
- (void)setTrackColor:(UIColor *)trackColor { _trackColor = trackColor; self.backgroundColor = trackColor; }
- (void)setProgress:(CGFloat)progress { _progress = MIN(1.0, MAX(0.0, progress)); [self setNeedsLayout]; }

- (void)layoutSubviews {
    [super layoutSubviews];
    _fillView.frame = CGRectMake(0, 0, self.bounds.size.width * _progress, self.bounds.size.height);
}

@end

#pragma mark - DCTouchTestViewController

@interface DCTouchCanvas : UIView
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *activePoints;
@property (nonatomic, strong) NSMutableArray<NSValue *> *trailPoints;
@property (nonatomic, assign) NSInteger maxTouches;
@end

@implementation DCTouchCanvas

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = DC_BG;
        self.multipleTouchEnabled = YES;
        _activePoints = [NSMutableArray array];
        _trailPoints = [NSMutableArray array];
    }
    return self;
}

- (void)updateTouches:(UIEvent *)event {
    [_activePoints removeAllObjects];
    for (UITouch *t in [event allTouches]) {
        if (t.phase == UITouchPhaseBegan || t.phase == UITouchPhaseMoved || t.phase == UITouchPhaseStationary) {
            CGPoint pt = [t locationInView:self];
            CGFloat rad = [t respondsToSelector:@selector(majorRadius)] ? t.majorRadius : 36.0;
            if (rad < 16.0) rad = 36.0;
            [_activePoints addObject:@{@"pt": [NSValue valueWithCGPoint:pt], @"r": @(rad)}];
            [_trailPoints addObject:[NSValue valueWithCGPoint:pt]];
            if (_trailPoints.count > 220) [_trailPoints removeObjectAtIndex:0];
        }
    }
    if ((NSInteger)_activePoints.count > _maxTouches) _maxTouches = _activePoints.count;
    [self setNeedsDisplay];
}

- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self updateTouches:e]; }
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self updateTouches:e]; }
- (void)touchesEnded:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self updateTouches:e]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self updateTouches:e]; }

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    // Draw subtle grid
    CGContextSetStrokeColorWithColor(ctx, DCRGBA(46, 58, 78, 0.25).CGColor);
    CGContextSetLineWidth(ctx, 1.0);
    for (CGFloat x = 64; x < rect.size.width; x += 64) { CGContextMoveToPoint(ctx, x, 0); CGContextAddLineToPoint(ctx, x, rect.size.height); }
    for (CGFloat y = 64; y < rect.size.height; y += 64) { CGContextMoveToPoint(ctx, 0, y); CGContextAddLineToPoint(ctx, rect.size.width, y); }
    CGContextStrokePath(ctx);

    // Draw trail dots
    CGContextSetFillColorWithColor(ctx, [DC_ACCENT colorWithAlphaComponent:0.35].CGColor);
    for (NSValue *v in _trailPoints) {
        CGPoint tp = v.CGPointValue;
        CGContextFillEllipseInRect(ctx, CGRectMake(tp.x - 3, tp.y - 3, 6, 6));
    }

    NSArray<UIColor *> *palette = @[DC_ACCENT, DC_GREEN, DC_AMBER, DC_RED, DC_PURPLE,
                                    DCRGB(244, 114, 182), DCRGB(45, 212, 191), DCRGB(251, 146, 60)];

    NSString *info = [NSString stringWithFormat:@"Aktywne punkty dotyku: %lu  |  Rekord: %ld\nDotknij ekranu wieloma palcami jednocześnie",
                      (unsigned long)_activePoints.count, (long)_maxTouches];
    [info drawAtPoint:CGPointMake(24, 72) withAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:17], NSForegroundColorAttributeName: DC_SUBTEXT}];

    for (NSUInteger i = 0; i < _activePoints.count; i++) {
        CGPoint p = [_activePoints[i][@"pt"] CGPointValue];
        CGFloat rad = [_activePoints[i][@"r"] doubleValue];
        UIColor *c = palette[i % palette.count];
        CGContextSetStrokeColorWithColor(ctx, [c colorWithAlphaComponent:0.5].CGColor);
        CGContextSetLineWidth(ctx, 1.0);
        CGContextMoveToPoint(ctx, 0, p.y); CGContextAddLineToPoint(ctx, rect.size.width, p.y);
        CGContextMoveToPoint(ctx, p.x, 0); CGContextAddLineToPoint(ctx, p.x, rect.size.height);
        CGContextStrokePath(ctx);

        CGRect circle = CGRectMake(p.x - rad, p.y - rad, rad * 2, rad * 2);
        CGContextSetFillColorWithColor(ctx, [c colorWithAlphaComponent:0.25].CGColor);
        CGContextFillEllipseInRect(ctx, circle);
        CGContextSetStrokeColorWithColor(ctx, c.CGColor);
        CGContextSetLineWidth(ctx, 3.0);
        CGContextStrokeEllipseInRect(ctx, circle);

        NSString *lbl = [NSString stringWithFormat:@"#%lu (%.0f, %.0f) r=%.0f", (unsigned long)(i + 1), p.x, p.y, rad];
        [lbl drawAtPoint:CGPointMake(p.x + rad + 6, p.y - 10)
          withAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:13], NSForegroundColorAttributeName: c}];
    }
}

@end

@implementation DCTouchTestViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    DCTouchCanvas *canvas = [[DCTouchCanvas alloc] initWithFrame:self.view.bounds];
    canvas.tag = 401;
    canvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:canvas];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(20, 20, 110, 38);
    closeBtn.backgroundColor = DC_CARD;
    closeBtn.layer.cornerRadius = 8;
    closeBtn.layer.borderColor = DC_BORDER.CGColor;
    closeBtn.layer.borderWidth = 1;
    [closeBtn setTitle:@"Zamknij" forState:UIControlStateNormal];
    [closeBtn setTitleColor:DC_TEXT forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [closeBtn addTarget:self action:@selector(closeSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    UIButton *clrBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    clrBtn.frame = CGRectMake(142, 20, 130, 38);
    clrBtn.backgroundColor = DC_CARD;
    clrBtn.layer.cornerRadius = 8;
    clrBtn.layer.borderColor = DC_BORDER.CGColor;
    clrBtn.layer.borderWidth = 1;
    [clrBtn setTitle:@"Wyczyść ślad" forState:UIControlStateNormal];
    [clrBtn setTitleColor:DC_ACCENT forState:UIControlStateNormal];
    clrBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [clrBtn addTarget:self action:@selector(clearTrail) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:clrBtn];
}

- (void)clearTrail {
    DCTouchCanvas *c = (DCTouchCanvas *)[self.view viewWithTag:401];
    [c.trailPoints removeAllObjects];
    c.maxTouches = 0;
    [c setNeedsDisplay];
}

- (void)closeSelf { [self dismissViewControllerAnimated:YES completion:nil]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

@end

#pragma mark - DCScreenTestViewController (Colors + Gradient + Grid + Checkerboard)

@interface DCScreenPatternView : UIView
@property (nonatomic, assign) NSInteger mode;
@end

@implementation DCScreenPatternView
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    NSArray<UIColor *> *solids = @[[UIColor redColor], [UIColor greenColor], [UIColor blueColor],
                                   [UIColor whiteColor], [UIColor blackColor], [UIColor colorWithWhite:0.5 alpha:1.0],
                                   [UIColor cyanColor], [UIColor magentaColor], [UIColor yellowColor]];
    if (_mode < (NSInteger)solids.count) {
        [solids[_mode] setFill];
        CGContextFillRect(ctx, rect);
    } else if (_mode == 9) {
        // Grayscale gradient
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        NSArray *cols = @[(__bridge id)[UIColor blackColor].CGColor, (__bridge id)[UIColor whiteColor].CGColor];
        CGGradientRef g = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)cols, NULL);
        CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0), CGPointMake(rect.size.width, 0), 0);
        CGGradientRelease(g);
        CGColorSpaceRelease(cs);
    } else if (_mode == 10) {
        // Color bars
        NSArray<UIColor *> *bars = @[[UIColor whiteColor], [UIColor yellowColor], [UIColor cyanColor],
                                     [UIColor greenColor], [UIColor magentaColor], [UIColor redColor],
                                     [UIColor blueColor], [UIColor blackColor]];
        CGFloat bw = rect.size.width / bars.count;
        for (NSUInteger i = 0; i < bars.count; i++) {
            [bars[i] setFill];
            CGContextFillRect(ctx, CGRectMake(i * bw, 0, bw + 1, rect.size.height));
        }
    } else {
        // Checkerboard
        CGFloat sz = 32.0;
        for (int y = 0; y * sz < rect.size.height; y++) {
            for (int x = 0; x * sz < rect.size.width; x++) {
                [((x + y) % 2 == 0 ? [UIColor whiteColor] : [UIColor blackColor]) setFill];
                CGContextFillRect(ctx, CGRectMake(x * sz, y * sz, sz, sz));
            }
        }
    }
}
@end

@interface DCScreenTestViewController ()
@property (nonatomic, strong) DCScreenPatternView *patternView;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) NSArray<NSString *> *names;
@end

@implementation DCScreenTestViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    _names = @[@"Czerwony", @"Zielony", @"Niebieski", @"Biały", @"Czarny", @"Szary 50%",
               @"Cyjan", @"Magenta", @"Żółty", @"Gradient szarości", @"Pasy kolorów RGB", @"Szachownica"];
    _patternView = [[DCScreenPatternView alloc] initWithFrame:self.view.bounds];
    _patternView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_patternView];

    _hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 24, self.view.bounds.size.width - 170, 44)];
    _hintLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _hintLabel.backgroundColor = DCRGBA(0, 0, 0, 0.6);
    _hintLabel.textColor = [UIColor whiteColor];
    _hintLabel.font = [UIFont boldSystemFontOfSize:15];
    _hintLabel.textAlignment = NSTextAlignmentCenter;
    _hintLabel.layer.cornerRadius = 8;
    _hintLabel.layer.masksToBounds = YES;
    [self.view addSubview:_hintLabel];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(self.view.bounds.size.width - 130, 24, 106, 40);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    closeBtn.backgroundColor = DCRGBA(0, 0, 0, 0.65);
    closeBtn.layer.cornerRadius = 8;
    [closeBtn setTitle:@"Zamknij" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [closeBtn addTarget:self action:@selector(closeSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    [self.view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(nextMode)]];
    [self updateLabel];
}

- (void)updateLabel {
    _hintLabel.text = [NSString stringWithFormat:@"  %@ — Dotknij ekranu (%ld/%lu)  ",
                       _names[_patternView.mode], (long)(_patternView.mode + 1), (unsigned long)_names.count];
}

- (void)nextMode {
    _patternView.mode = (_patternView.mode + 1) % _names.count;
    [_patternView setNeedsDisplay];
    [self updateLabel];
}

- (void)closeSelf { [self dismissViewControllerAnimated:YES completion:nil]; }
- (BOOL)prefersStatusBarHidden { return YES; }

@end

#pragma mark - DCAudioMicTestViewController (Tone Generator + Live Mic VU Meter)

@interface DCAudioMicTestViewController ()
@property (nonatomic, strong) AVAudioPlayer *player;
@property (nonatomic, strong) AVAudioRecorder *recorder;
@property (nonatomic, copy) NSString *micTempPath;
@property (nonatomic, strong) NSTimer *vuTimer;
@property (nonatomic, strong) DCProgressBarView *vuBar;
@property (nonatomic, strong) UILabel *vuLabel;
@property (nonatomic, strong) UILabel *toneStatus;
@property (nonatomic, assign) float peakDb;
@end

@implementation DCAudioMicTestViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DC_BG;
    _peakDb = -160.0f;

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(24, 24, 480, 32)];
    hdr.text = @"Test dźwięku, głośników i mikrofonu";
    hdr.font = [UIFont boldSystemFontOfSize:22];
    hdr.textColor = DC_ACCENT;
    [self.view addSubview:hdr];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(self.view.bounds.size.width - 130, 22, 106, 38);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    closeBtn.backgroundColor = DC_CARD;
    closeBtn.layer.cornerRadius = 8;
    closeBtn.layer.borderColor = DC_BORDER.CGColor;
    closeBtn.layer.borderWidth = 1;
    [closeBtn setTitle:@"Zamknij" forState:UIControlStateNormal];
    [closeBtn setTitleColor:DC_TEXT forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [closeBtn addTarget:self action:@selector(closeSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    // Tone generator buttons (responsive 3-column grid)
    CGFloat vw = self.view.bounds.size.width;
    CGFloat btnW = (vw - 48 - 24) / 3.0;
    NSArray *titles = @[@"Ton 440 Hz (A4)", @"Ton 1000 Hz", @"Ton 2500 Hz", @"Kanał Lewy (L)", @"Kanał Prawy (R)", @"Stop"];
    for (NSInteger i = 0; i < titles.count; i++) {
        NSInteger row = i / 3, col = i % 3;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(24 + col * (btnW + 12), 86 + row * 62, btnW, 48);
        b.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        b.backgroundColor = DC_CARD;
        b.layer.cornerRadius = 10;
        b.layer.borderWidth = 1;
        b.layer.borderColor = (i == 5 ? DC_RED : DC_ACCENT).CGColor;
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:(i == 5 ? DC_RED : DC_TEXT) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:15];
        b.tag = 100 + i;
        [b addTarget:self action:@selector(toneTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
    }

    _toneStatus = [[UILabel alloc] initWithFrame:CGRectMake(24, 218, vw - 48, 26)];
    _toneStatus.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _toneStatus.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _toneStatus.textColor = DC_SUBTEXT;
    _toneStatus.text = @"Wybierz ton testowy powyżej (syntezowany sygnał PCM 44.1 kHz Stereo).";
    [self.view addSubview:_toneStatus];

    // Microphone VU Meter section (responsive width)
    UIView *micCard = [[UIView alloc] initWithFrame:CGRectMake(24, 270, vw - 48, 150)];
    micCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    micCard.backgroundColor = DC_CARD;
    micCard.layer.cornerRadius = 12;
    micCard.layer.borderColor = DC_BORDER.CGColor;
    micCard.layer.borderWidth = 1;
    [self.view addSubview:micCard];

    UILabel *mTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 14, vw - 80, 22)];
    mTitle.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    mTitle.text = @"MIKROFON — POZIOM DŹWIĘKU NA ŻYWO (VU METER)";
    mTitle.font = [UIFont boldSystemFontOfSize:13];
    mTitle.textColor = DC_GREEN;
    [micCard addSubview:mTitle];

    _vuLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 46, vw - 80, 32)];
    _vuLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _vuLabel.font = [UIFont fontWithName:@"Menlo-Bold" size:17] ?: [UIFont boldSystemFontOfSize:17];
    _vuLabel.textColor = DC_TEXT;
    _vuLabel.adjustsFontSizeToFitWidth = YES;
    _vuLabel.text = @"Uruchamianie mikrofonu...";
    [micCard addSubview:_vuLabel];

    _vuBar = [[DCProgressBarView alloc] initWithFrame:CGRectMake(16, 92, vw - 80, 28)];
    _vuBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _vuBar.barColor = DC_GREEN;
    [micCard addSubview:_vuBar];

    [self startMicMeter];
}

- (NSData *)generateSineWavFreq:(double)freq duration:(double)dur channelMode:(int)chanMode {
    // chanMode: 0=both, 1=left, 2=right
    int sampleRate = 44100;
    int numSamples = (int)(sampleRate * dur);
    int dataSize = numSamples * 4; // 16-bit stereo = 4 bytes/sample
    NSMutableData *wav = [NSMutableData dataWithCapacity:44 + dataSize];

    uint32_t chunkSize = 36 + dataSize;
    uint32_t fmtSize = 16;
    uint16_t audioFmt = 1, numCh = 2, blockAlign = 4, bitsPerSample = 16;
    uint32_t sr = sampleRate, byteRate = sampleRate * 4, dSize = dataSize;

    [wav appendBytes:"RIFF" length:4]; [wav appendBytes:&chunkSize length:4];
    [wav appendBytes:"WAVE" length:4]; [wav appendBytes:"fmt " length:4];
    [wav appendBytes:&fmtSize length:4]; [wav appendBytes:&audioFmt length:2];
    [wav appendBytes:&numCh length:2]; [wav appendBytes:&sr length:4];
    [wav appendBytes:&byteRate length:4]; [wav appendBytes:&blockAlign length:2];
    [wav appendBytes:&bitsPerSample length:2]; [wav appendBytes:"data" length:4];
    [wav appendBytes:&dSize length:4];

    int16_t *pcm = malloc(dataSize);
    for (int i = 0; i < numSamples; i++) {
        double s = sin(2.0 * M_PI * freq * (double)i / (double)sampleRate) * 24000.0;
        int16_t val = (int16_t)s;
        pcm[i * 2]     = (chanMode == 2) ? 0 : val;
        pcm[i * 2 + 1] = (chanMode == 1) ? 0 : val;
    }
    [wav appendBytes:pcm length:dataSize];
    free(pcm);
    return wav;
}

- (void)toneTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - 100;
    if (idx == 5) {
        [_player stop];
        _toneStatus.text = @"Zatrzymano odtwarzanie.";
        return;
    }
    double freq = 440.0;
    int ch = 0;
    NSString *desc = @"440 Hz Stereo";
    if (idx == 1) { freq = 1000.0; desc = @"1000 Hz Stereo"; }
    else if (idx == 2) { freq = 2500.0; desc = @"2500 Hz Stereo"; }
    else if (idx == 3) { freq = 660.0; ch = 1; desc = @"660 Hz — Tylko LEWY kanał"; }
    else if (idx == 4) { freq = 660.0; ch = 2; desc = @"660 Hz — Tylko PRAWY kanał"; }

    NSData *wav = [self generateSineWavFreq:freq duration:2.5 channelMode:ch];
    _player = [[AVAudioPlayer alloc] initWithData:wav error:nil];
    [_player play];
    _toneStatus.text = [NSString stringWithFormat:@"Odtwarzanie: %@ (2.5 s)", desc];
    if (_recorder && !_recorder.isRecording) {
        [_recorder record];
    }
}

- (void)startMicMeter {
    AVAudioSession *sess = [AVAudioSession sharedInstance];
    [sess setCategory:AVAudioSessionCategoryPlayAndRecord
          withOptions:(AVAudioSessionCategoryOptionDefaultToSpeaker | AVAudioSessionCategoryOptionMixWithOthers)
                error:nil];
    [sess setActive:YES error:nil];

    // FIX: Record LinearPCM to a real temp file (not /dev/null + IMA4 which stalls on iOS 8!)
    _micTempPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"devcheck_mic_vu.caf"];
    [[NSFileManager defaultManager] removeItemAtPath:_micTempPath error:nil];

    NSDictionary *settings = @{
        AVFormatIDKey: @(kAudioFormatLinearPCM),
        AVSampleRateKey: @(16000.0),
        AVNumberOfChannelsKey: @(1),
        AVLinearPCMBitDepthKey: @(16),
        AVLinearPCMIsBigEndianKey: @(NO),
        AVLinearPCMIsFloatKey: @(NO)
    };
    NSURL *url = [NSURL fileURLWithPath:_micTempPath];
    NSError *err = nil;
    _recorder = [[AVAudioRecorder alloc] initWithURL:url settings:settings error:&err];
    if (_recorder && [_recorder prepareToRecord]) {
        _recorder.meteringEnabled = YES;
        [_recorder record];
        _vuTimer = [NSTimer scheduledTimerWithTimeInterval:0.08 target:self selector:@selector(tickVU) userInfo:nil repeats:YES];
    } else {
        _vuLabel.text = [NSString stringWithFormat:@"Mikrofon niedostępny: %@", err.localizedDescription ?: @"brak dostępu"];
    }
}

- (void)tickVU {
    if (!_recorder) return;
    if (!_recorder.isRecording) {
        [_recorder record];
    }
    [_recorder updateMeters];
    float avg = [_recorder averagePowerForChannel:0];
    float pk  = [_recorder peakPowerForChannel:0];
    if (pk > _peakDb) _peakDb = pk;
    CGFloat norm = (CGFloat)((avg + 60.0f) / 60.0f);
    norm = MIN(1.0f, MAX(0.0f, norm));
    _vuBar.progress = norm;
    _vuBar.barColor = (norm > 0.8 ? DC_RED : (norm > 0.55 ? DC_AMBER : DC_GREEN));
    _vuLabel.text = [NSString stringWithFormat:@"Średni: %6.1f dBFS   |   Chwilowy szczyt: %6.1f dBFS   |   Maks: %6.1f dBFS", avg, pk, _peakDb];
}

- (void)closeSelf {
    [_vuTimer invalidate];
    _vuTimer = nil;
    [_recorder stop];
    _recorder = nil;
    [_player stop];
    _player = nil;
    if (_micTempPath) {
        [[NSFileManager defaultManager] removeItemAtPath:_micTempPath error:nil];
    }
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

@end

#pragma mark - DCCameraTestViewController

@interface DCCameraTestViewController ()
@property (nonatomic, strong) AVCaptureSession *session;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *preview;
@property (nonatomic, assign) AVCaptureDevicePosition position;
@property (nonatomic, strong) UILabel *infoLbl;
@end

@implementation DCCameraTestViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    _position = AVCaptureDevicePositionBack;
    [self startCamera];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(20, 24, 110, 40);
    closeBtn.backgroundColor = DCRGBA(0, 0, 0, 0.65);
    closeBtn.layer.cornerRadius = 8;
    [closeBtn setTitle:@"Zamknij" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [closeBtn addTarget:self action:@selector(closeSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    UIButton *flipBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    flipBtn.frame = CGRectMake(144, 24, 170, 40);
    flipBtn.backgroundColor = DCRGBA(0, 0, 0, 0.65);
    flipBtn.layer.cornerRadius = 8;
    [flipBtn setTitle:@"Przełącz kamerę" forState:UIControlStateNormal];
    [flipBtn setTitleColor:DC_ACCENT forState:UIControlStateNormal];
    flipBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [flipBtn addTarget:self action:@selector(flipCamera) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:flipBtn];

    _infoLbl = [[UILabel alloc] initWithFrame:CGRectMake(20, self.view.bounds.size.height - 54, self.view.bounds.size.width - 40, 34)];
    _infoLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    _infoLbl.backgroundColor = DCRGBA(0, 0, 0, 0.6);
    _infoLbl.textColor = DC_GREEN;
    _infoLbl.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _infoLbl.textAlignment = NSTextAlignmentCenter;
    _infoLbl.layer.cornerRadius = 8;
    _infoLbl.layer.masksToBounds = YES;
    [self.view addSubview:_infoLbl];
}

- (void)startCamera {
    [_session stopRunning];
    [_preview removeFromSuperlayer];

    AVCaptureDevice *dev = nil;
    for (AVCaptureDevice *d in [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo]) {
        if (d.position == _position) { dev = d; break; }
    }
    if (!dev) dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!dev) return;

    _session = [[AVCaptureSession alloc] init];
    _session.sessionPreset = AVCaptureSessionPresetHigh;
    AVCaptureDeviceInput *inp = [AVCaptureDeviceInput deviceInputWithDevice:dev error:nil];
    if (inp && [_session canAddInput:inp]) [_session addInput:inp];

    _preview = [AVCaptureVideoPreviewLayer layerWithSession:_session];
    _preview.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _preview.frame = self.view.bounds;
    [self updatePreviewOrientation];
    [self.view.layer insertSublayer:_preview atIndex:0];
    [_session startRunning];

    CMVideoDimensions dim = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription);
    _infoLbl.text = [NSString stringWithFormat:@"%@  •  Aktywny podgląd: %d × %d", dev.localizedName, dim.width, dim.height];
}

- (void)updatePreviewOrientation {
    if (_preview.connection && _preview.connection.isVideoOrientationSupported) {
        UIInterfaceOrientation io = [[UIApplication sharedApplication] statusBarOrientation];
        AVCaptureVideoOrientation vo = AVCaptureVideoOrientationPortrait;
        if (io == UIInterfaceOrientationLandscapeLeft) vo = AVCaptureVideoOrientationLandscapeLeft;
        else if (io == UIInterfaceOrientationLandscapeRight) vo = AVCaptureVideoOrientationLandscapeRight;
        else if (io == UIInterfaceOrientationPortraitUpsideDown) vo = AVCaptureVideoOrientationPortraitUpsideDown;
        _preview.connection.videoOrientation = vo;
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _preview.frame = self.view.bounds;
    [self updatePreviewOrientation];
}

- (void)flipCamera {
    _position = (_position == AVCaptureDevicePositionBack) ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack;
    [self startCamera];
}

- (void)closeSelf {
    [_session stopRunning];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

@end

#pragma mark - DCLogViewerViewController

@interface DCLogViewerViewController ()
@property (nonatomic, copy) NSString *viewerTitle;
@property (nonatomic, copy) NSString *viewerText;
@end

@implementation DCLogViewerViewController

- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text {
    self = [super init];
    if (self) { _viewerTitle = title; _viewerText = text; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DC_BG;

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(20, 24, self.view.bounds.size.width - 260, 32)];
    hdr.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    hdr.text = _viewerTitle;
    hdr.font = [UIFont boldSystemFontOfSize:18];
    hdr.textColor = DC_ACCENT;
    [self.view addSubview:hdr];

    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    copyBtn.frame = CGRectMake(self.view.bounds.size.width - 224, 22, 96, 36);
    copyBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    copyBtn.backgroundColor = DC_CARD;
    copyBtn.layer.cornerRadius = 8;
    [copyBtn setTitle:@"Kopiuj" forState:UIControlStateNormal];
    [copyBtn setTitleColor:DC_GREEN forState:UIControlStateNormal];
    copyBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [copyBtn addTarget:self action:@selector(copyAll) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:copyBtn];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(self.view.bounds.size.width - 118, 22, 98, 36);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    closeBtn.backgroundColor = DC_CARD;
    closeBtn.layer.cornerRadius = 8;
    [closeBtn setTitle:@"Zamknij" forState:UIControlStateNormal];
    [closeBtn setTitleColor:DC_TEXT forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [closeBtn addTarget:self action:@selector(closeSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(16, 68, self.view.bounds.size.width - 32, self.view.bounds.size.height - 84)];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.backgroundColor = DC_CARD;
    tv.textColor = DC_TEXT;
    tv.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    tv.editable = NO;
    tv.layer.cornerRadius = 10;
    tv.text = _viewerText ?: @"Brak treści.";
    [self.view addSubview:tv];
}

- (void)copyAll { [UIPasteboard generalPasteboard].string = _viewerText ?: @""; }
- (void)closeSelf { [self dismissViewControllerAnimated:YES completion:nil]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

@end

#pragma mark - DCShellViewController (Root Terminal)

@interface DCShellViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UITextField *cmdField;
@property (nonatomic, strong) UITextView *outputView;
@end

@implementation DCShellViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DC_BG;
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(20, 22, w - 240, 32)];
    hdr.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    hdr.text = @"Root Terminal (Shell #)";
    hdr.font = [UIFont boldSystemFontOfSize:20];
    hdr.textColor = DC_GREEN;
    [self.view addSubview:hdr];

    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    copyBtn.frame = CGRectMake(w - 220, 20, 92, 36);
    copyBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    copyBtn.backgroundColor = DC_CARD;
    copyBtn.layer.cornerRadius = 8;
    [copyBtn setTitle:@"Kopiuj" forState:UIControlStateNormal];
    [copyBtn setTitleColor:DC_ACCENT forState:UIControlStateNormal];
    copyBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [copyBtn addTarget:self action:@selector(copyOut) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:copyBtn];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(w - 118, 20, 98, 36);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    closeBtn.backgroundColor = DC_CARD;
    closeBtn.layer.cornerRadius = 8;
    [closeBtn setTitle:@"Zamknij" forState:UIControlStateNormal];
    [closeBtn setTitleColor:DC_TEXT forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [closeBtn addTarget:self action:@selector(closeSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    // Command input bar
    _cmdField = [[UITextField alloc] initWithFrame:CGRectMake(20, 68, w - 150, 40)];
    _cmdField.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _cmdField.backgroundColor = DC_CARD;
    _cmdField.textColor = DC_GREEN;
    _cmdField.font = [UIFont fontWithName:@"Menlo" size:14] ?: [UIFont systemFontOfSize:14];
    _cmdField.layer.cornerRadius = 8;
    _cmdField.layer.borderWidth = 1;
    _cmdField.layer.borderColor = DC_BORDER.CGColor;
    _cmdField.autocorrectionType = UITextAutocorrectionTypeNo;
    _cmdField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _cmdField.returnKeyType = UIReturnKeyGo;
    _cmdField.delegate = self;
    _cmdField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 40)];
    _cmdField.leftViewMode = UITextFieldViewModeAlways;
    _cmdField.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Wpisz komendę shell (np. id; uname -a; df -h)..."
                                                                      attributes:@{NSForegroundColorAttributeName: DC_SUBTEXT}];
    [self.view addSubview:_cmdField];

    UIButton *runBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    runBtn.frame = CGRectMake(w - 120, 68, 100, 40);
    runBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    runBtn.backgroundColor = DC_GREEN;
    runBtn.layer.cornerRadius = 8;
    [runBtn setTitle:@"Wykonaj" forState:UIControlStateNormal];
    [runBtn setTitleColor:DC_BG forState:UIControlStateNormal];
    runBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [runBtn addTarget:self action:@selector(runTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:runBtn];

    // Quick preset buttons in horizontal UIScrollView (never clips in Portrait!)
    UIScrollView *presetBar = [[UIScrollView alloc] initWithFrame:CGRectMake(20, 118, w - 40, 34)];
    presetBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    presetBar.showsHorizontalScrollIndicator = NO;
    [self.view addSubview:presetBar];
    NSArray *presets = @[@"uname -a", @"df -h", @"nvram -p", @"launchctl list", @"dpkg -l", @"cat /etc/hosts"];
    CGFloat px = 0;
    for (NSInteger i = 0; i < presets.count; i++) {
        UIButton *p = [UIButton buttonWithType:UIButtonTypeSystem];
        p.frame = CGRectMake(px, 2, 118, 30);
        p.backgroundColor = DC_CARD_ALT;
        p.layer.cornerRadius = 6;
        p.layer.borderColor = DC_BORDER.CGColor;
        p.layer.borderWidth = 1;
        [p setTitle:presets[i] forState:UIControlStateNormal];
        [p setTitleColor:DC_ACCENT forState:UIControlStateNormal];
        p.titleLabel.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
        p.titleLabel.adjustsFontSizeToFitWidth = YES;
        p.tag = 300 + i;
        [p addTarget:self action:@selector(presetTapped:) forControlEvents:UIControlEventTouchUpInside];
        [presetBar addSubview:p];
        px += 126;
    }
    presetBar.contentSize = CGSizeMake(px, 34);

    _outputView = [[UITextView alloc] initWithFrame:CGRectMake(20, 158, w - 40, h - 176)];
    _outputView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _outputView.backgroundColor = DCRGB(10, 13, 18);
    _outputView.textColor = DC_TEXT;
    _outputView.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    _outputView.editable = NO;
    _outputView.layer.cornerRadius = 10;
    _outputView.layer.borderColor = DC_BORDER.CGColor;
    _outputView.layer.borderWidth = 1;
    _outputView.text = @"root@iPad:~# Gotowy. Wybierz preset lub wpisz własną komendę.\n";
    [self.view addSubview:_outputView];
}

- (void)presetTapped:(UIButton *)sender {
    _cmdField.text = sender.titleLabel.text;
    [self executeCmd:_cmdField.text];
}

- (void)runTapped {
    [_cmdField resignFirstResponder];
    [self executeCmd:_cmdField.text];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self runTapped];
    return YES;
}

- (void)executeCmd:(NSString *)cmd {
    if (cmd.length == 0) return;
    _outputView.text = [NSString stringWithFormat:@"root@iPad:~# %@\nWykonywanie...\n", cmd];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *res = [[SysProbe shared] runRootCommand:cmd];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.outputView.text = [NSString stringWithFormat:@"root@iPad:~# %@\n\n%@", cmd, res];
        });
    });
}

- (void)copyOut { [UIPasteboard generalPasteboard].string = _outputView.text ?: @""; }
- (void)closeSelf { [self dismissViewControllerAnimated:YES completion:nil]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

@end
