#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class PMHomeViewController;

@interface PMOperator : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *shortName;
@property (nonatomic, copy) NSString *plmn;
@property (nonatomic, copy) NSString *note;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic, copy) NSArray<NSString *> *caps;
@end

@interface PMHomeViewController : UIViewController
@end

@interface PMWizardViewController : UIViewController
@property (nonatomic, strong) PMOperator *op;
@property (nonatomic, assign) NSInteger initialMode; // 0=正常 1=强刷
@end

@interface PMForceViewController : UIViewController
@property (nonatomic, strong) PMOperator *op;
@end

// 简易 toast
void PMToast(UIView *host, NSString *text);

NS_ASSUME_NONNULL_END
