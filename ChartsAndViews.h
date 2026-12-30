#import <UIKit/UIKit.h>

#define DCRGB(r,g,b) [UIColor colorWithRed:(r)/255.0 green:(g)/255.0 blue:(b)/255.0 alpha:1.0]
#define DCRGBA(r,g,b,a) [UIColor colorWithRed:(r)/255.0 green:(g)/255.0 blue:(b)/255.0 alpha:(a)]

#define DC_BG        DCRGB(14, 18, 24)
#define DC_HEADER    DCRGB(20, 26, 36)
#define DC_CARD      DCRGB(26, 33, 45)
#define DC_CARD_ALT  DCRGB(32, 41, 56)
#define DC_BORDER    DCRGB(46, 58, 78)
#define DC_ACCENT    DCRGB(56, 189, 248)
#define DC_GREEN     DCRGB(52, 211, 153)
#define DC_AMBER     DCRGB(251, 191, 36)
#define DC_RED       DCRGB(248, 113, 113)
#define DC_PURPLE    DCRGB(167, 139, 250)
#define DC_TEXT      DCRGB(241, 245, 249)
#define DC_SUBTEXT   DCRGB(148, 163, 184)

@interface DCLineChartView : UIView
@property (nonatomic, strong) UIColor *lineColor;
@property (nonatomic, strong) UIColor *secondaryLineColor;
@property (nonatomic, assign) double maxValue;
@property (nonatomic, assign) BOOL autoScale;
@property (nonatomic, assign) NSUInteger maxPoints;
- (void)pushValue:(double)value;
- (void)pushValue:(double)value secondaryValue:(double)secValue;
- (void)clear;
@end

@interface DCProgressBarView : UIView
@property (nonatomic, assign) CGFloat progress;
@property (nonatomic, strong) UIColor *barColor;
@property (nonatomic, strong) UIColor *trackColor;
@end

@interface DCTouchTestViewController : UIViewController
@end

@interface DCScreenTestViewController : UIViewController
@end

@interface DCAudioMicTestViewController : UIViewController
@end

@interface DCCameraTestViewController : UIViewController
@end

@interface DCLogViewerViewController : UIViewController
- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text;
@end

@interface DCShellViewController : UIViewController
@end
