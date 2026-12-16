// iOS 27 Liquid Glass 外观皮肤：仅改系统控件显示（UIAppearance + UIBlurEffect 毛玻璃层），
// 不 hook / 不调用极速 IPCC 的任何功能类，功能逻辑一行不碰。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static const NSInteger kGlassNavTag = 9091;
static const NSInteger kGlassTabTag = 9092;

#pragma mark - UIAppearance 基础样式
__attribute__((constructor)) static void installGlassAppearance(void) {
    @autoreleasepool {
        if (@available(iOS 13.0, *)) {
            UIColor *blue = [UIColor systemBlueColor];

            UIView *v = [UIView appearance];
            v.tintColor = blue;

            UINavigationBarAppearance *nav = [[UINavigationBarAppearance alloc] init];
            [nav configureWithDefaultBackground];
            nav.backgroundColor = [UIColor clearColor];
            nav.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor labelColor]};
            nav.largeTitleTextAttributes = @{
                NSForegroundColorAttributeName: [UIColor labelColor],
                NSFontAttributeName: [UIFont boldSystemFontOfSize:34 weight:UIFontWeightBold]
            };
            nav.shadowColor = [UIColor clearColor];
            UINavigationBar *navBar = [UINavigationBar appearance];
            navBar.standardAppearance = nav;
            navBar.compactAppearance = nav;
            navBar.scrollEdgeAppearance = nav;
            navBar.prefersLargeTitles = YES;
            navBar.translucent = YES;

            UITabBarAppearance *tab = [[UITabBarAppearance alloc] init];
            [tab configureWithDefaultBackground];
            tab.backgroundColor = [UIColor clearColor];
            UITabBar *tabBar = [UITabBar appearance];
            tabBar.standardAppearance = tab;
            if (@available(iOS 15.0, *)) { tabBar.scrollEdgeAppearance = tab; }
            tabBar.translucent = YES;
            tabBar.tintColor = blue;

            [UITableView appearance].backgroundColor = [UIColor systemGroupedBackgroundColor];
            [UITableViewCell appearance].backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
            [[UISwitch appearance] setOnTintColor:blue];
            [[UISegmentedControl appearance] setTintColor:blue];
            [[UIProgressView appearance] setProgressTintColor:blue];
            [[UISlider appearance] setTintColor:blue];
        }
    }
}

#pragma mark - 真毛玻璃层：给导航栏 / TabBar 插 UIVisualEffectView
@interface UIViewController (Glass27)
- (void)glass27_viewDidLayoutSubviews;
@end

@implementation UIViewController (Glass27)
- (void)glass27_viewDidLayoutSubviews {
    // 交换后这里调用的是原始实现
    [self glass27_viewDidLayoutSubviews];

    if (@available(iOS 13.0, *)) {
        UINavigationBar *nav = self.navigationController.navigationBar;
        if (nav) {
            UIVisualEffectView *vev = (UIVisualEffectView *)[nav viewWithTag:kGlassNavTag];
            if (!vev) {
                UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
                vev = [[UIVisualEffectView alloc] initWithEffect:blur];
                vev.tag = kGlassNavTag;
                vev.userInteractionEnabled = NO;
                vev.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [nav insertSubview:vev atIndex:1];
            }
            vev.frame = nav.bounds;
        }

        UITabBar *tab = self.tabBarController.tabBar;
        if (tab) {
            UIVisualEffectView *vev = (UIVisualEffectView *)[tab viewWithTag:kGlassTabTag];
            if (!vev) {
                UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
                vev = [[UIVisualEffectView alloc] initWithEffect:blur];
                vev.tag = kGlassTabTag;
                vev.userInteractionEnabled = NO;
                vev.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [tab insertSubview:vev atIndex:1];
            }
            vev.frame = tab.bounds;
        }
    }
}
@end

__attribute__((constructor)) static void installGlassBlur(void) {
    Class cls = [UIViewController class];
    Method m1 = class_getInstanceMethod(cls, @selector(viewDidLayoutSubviews));
    Method m2 = class_getInstanceMethod(cls, @selector(glass27_viewDidLayoutSubviews));
    if (m1 && m2) method_exchangeImplementations(m1, m2);
}
