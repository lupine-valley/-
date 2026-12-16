// 18PM5G 外观皮肤：仅通过 UIAppearance 改系统控件显示，不 hook / 不调用极速 IPCC 任何功能类。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

__attribute__((constructor)) static void installTheme18PM5G(void) {
    @autoreleasepool {
        if (@available(iOS 13.0, *)) {
            UIColor *blue = [UIColor systemBlueColor];
            UIColor *bg   = [UIColor systemGroupedBackgroundColor];
            UIColor *card = [UIColor secondarySystemGroupedBackgroundColor];

            UIView *v = [UIView appearance];
            [v setTintColor:blue];

            UINavigationBarAppearance *nav = [[UINavigationBarAppearance alloc] init];
            [nav configureWithOpaqueBackground];
            nav.backgroundColor = [UIColor systemBackgroundColor];
            nav.titleTextAttributes = @{NSForegroundColorAttributeName:[UIColor labelColor]};
            nav.largeTitleTextAttributes = @{NSForegroundColorAttributeName:[UIColor labelColor],
                                              NSFontAttributeName:[UIFont boldSystemFontOfSize:34 weight:UIFontWeightBold]};
            nav.shadowColor = [UIColor clearColor];
            [[UINavigationBar appearance] setStandardAppearance:nav];
            [[UINavigationBar appearance] setCompactAppearance:nav];
            [[UINavigationBar appearance] setScrollEdgeAppearance:nav];
            [[UINavigationBar appearance] setPrefersLargeTitles:YES];

            UITabBarAppearance *tab = [[UITabBarAppearance alloc] init];
            [tab configureWithOpaqueBackground];
            tab.backgroundColor = [UIColor systemBackgroundColor];
            [[UITabBar appearance] setStandardAppearance:tab];
            [[UITabBar appearance] setTintColor:blue];

            [[UITableView appearance] setBackgroundColor:bg];
            [[UITableViewCell appearance] setBackgroundColor:card];
            [[UISwitch appearance] setOnTintColor:blue];
            [[UISegmentedControl appearance] setTintColor:blue];
            [[UIProgressView appearance] setProgressTintColor:blue];
            [[UISlider appearance] setTintColor:blue];
        }
    }
}
