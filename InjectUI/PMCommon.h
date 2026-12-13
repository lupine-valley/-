#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// 设计稿配色（浅色 iOS 风格）
#define PM_BG        PMHex(0xF2F2F7)
#define PM_CARD      PMHex(0xFFFFFF)
#define PM_INK       PMHex(0x1C1C1E)
#define PM_SUB       PMHex(0x8E8E93)
#define PM_LINE      PMHex(0xE9E9EE)
#define PM_BLUE      PMHex(0x0A84FF)
#define PM_GREEN     PMHex(0x2FB45B)
#define PM_RED       PMHex(0xE03131)
#define PM_TELECOM   PMHex(0x0A5CAA)
#define PM_MOBILE    PMHex(0x0A9D4A)
#define PM_UNICOM    PMHex(0xE2231A)
#define PM_BROADCAST PMHex(0xE07B12)
#define PM_AMBER     PMHex(0xE07B12)

UIColor *PMHex(NSUInteger rgb);
UILabel *PMLabelText(NSString *text, CGFloat size, UIColor *color, UIFontWeight weight);
UIView  *PMCardView(void);
UIView  *PMFill(UIView *inner, UIEdgeInsets insets);

// 卡片标题行：左标题 + 右侧徽标
UIView *PMCardHeader(NSString *title, NSString *badge, UIColor *badgeColor, UIColor *badgeBg);

// 圆角小标签
UILabel *PMPill(NSString *text, UIColor *fg, UIColor *bg);

// 主按钮
UIButton *PMButton(NSString *title, UIColor *bg, UIColor *fg);

// 分隔线
UIView *PMHairline(void);

// 布局辅助
UIStackView *PMVStack(NSArray *views, CGFloat spacing);
UIStackView *PMHStack(NSArray *views, CGFloat spacing);
void PMPad(UIView *card, UIView *content, UIEdgeInsets insets);

NS_ASSUME_NONNULL_END
