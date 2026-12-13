#import <UIKit/UIKit.h>
#import "PMHomeViewController.h"

// 注入入口：dylib 加载后，等 App 首屏就绪，再把新界面全屏呈现。
// 原汉化 IPA 的界面与逻辑完全不动，只是在最上层叠加。

static NSInteger PMAttempts = 0;
static BOOL PMPresented = NO;

static UIWindow *PMKeyWindow(void) {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) return w;
            }
            if (ws.windows.count > 0) return ws.windows.firstObject;
        }
    }
    return UIApplication.sharedApplication.keyWindow;
}

static UIViewController *PMTopViewController(UIViewController *root) {
    UIViewController *top = root;
    NSInteger guard = 0;
    while (top.presentedViewController && guard < 8) {
        top = top.presentedViewController;
        guard++;
    }
    if ([top isKindOfClass:[UINavigationController class]]) {
        return PMTopViewController(((UINavigationController *)top).visibleViewController ?: top);
    }
    if ([top isKindOfClass:[UITabBarController class]]) {
        return PMTopViewController(((UITabBarController *)top).selectedViewController ?: top);
    }
    return top;
}

static void PMInstall(void);

static void PMRetry(void) {
    if (PMPresented) return;
    if (PMAttempts >= 60) return;
    PMAttempts++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        PMInstall();
    });
}

static void PMInstall(void) {
    if (PMPresented) return;

    UIWindow *win = PMKeyWindow();
    if (!win || !win.rootViewController) { PMRetry(); return; }

    // 原 App 启动动画/引导页可能尚未完成，等一小会儿再呈现
    if (PMAttempts < 3) { PMRetry(); return; }

    UIViewController *top = PMTopViewController(win.rootViewController);
    if (!top || top.isBeingPresented || top.isBeingDismissed) { PMRetry(); return; }

    PMHomeViewController *home = [[PMHomeViewController alloc] init];
    home.modalPresentationStyle = UIModalPresentationFullScreen;
    PMPresented = YES;
    [top presentViewController:home animated:YES completion:nil];
}

__attribute__((constructor)) static void PMPluginInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        PMAttempts = 0;
        PMInstall();
    });
}
