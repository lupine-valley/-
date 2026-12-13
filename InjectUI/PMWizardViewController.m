#import "PMHomeViewController.h"
#import "PMCommon.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - 进度条

@interface PMProgressBar : UIView
@property (nonatomic, assign) CGFloat progress;
@end

@implementation PMProgressBar {
    UIView *_fill;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = PMHex(0xE9E9EE);
        self.layer.cornerRadius = 4;
        self.layer.masksToBounds = YES;
        _fill = [[UIView alloc] init];
        _fill.backgroundColor = PM_BLUE;
        [self addSubview:_fill];
        [self.heightAnchor constraintEqualToConstant:8].active = YES;
    }
    return self;
}

- (void)setProgress:(CGFloat)progress {
    _progress = MAX(0, MIN(1, progress));
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width * _progress;
    _fill.frame = CGRectMake(0, 0, w, self.bounds.size.height);
    _fill.layer.cornerRadius = 4;
}

@end

#pragma mark - 卡片容器

@interface PMBoxView : UIView
@property (nonatomic, strong) UIStackView *stack;
- (void)add:(UIView *)v;
- (void)insert:(UIView *)v at:(NSInteger)idx;
@end

@implementation PMBoxView
- (instancetype)init {
    self = [super init];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = PM_CARD;
        self.layer.cornerRadius = 18;
        self.layer.borderWidth = 1;
        self.layer.borderColor = [[UIColor blackColor] colorWithAlphaComponent:0.04].CGColor;
        _stack = PMVStack(@[], 8);
        PMPad(self, _stack, UIEdgeInsetsMake(16, 16, 16, 16));
    }
    return self;
}
- (void)add:(UIView *)v { [self.stack addArrangedSubview:v]; }
- (void)insert:(UIView *)v at:(NSInteger)idx { [self.stack insertArrangedSubview:v atIndex:idx]; }
@end

#pragma mark - 向导

@interface PMWizardViewController ()
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *stepsBox;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *bodyStack;
@property (nonatomic, strong) UIButton *mainBtn;
@property (nonatomic, assign) NSInteger step;
@property (nonatomic, strong) PMProgressBar *bar;
@property (nonatomic, strong) UILabel *barHint;
@property (nonatomic, assign) BOOL flashing;
@property (nonatomic, strong) NSTimer *flashTimer;
@end

@implementation PMWizardViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.modalPresentationStyle = UIModalPresentationFullScreen;
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = PM_BG;
    self.step = 0;
    [self buildChrome];
    [self renderStep];
}

- (void)dealloc {
    [_flashTimer invalidate];
}

- (void)buildChrome {
    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    [back setTitle:@"‹ 返回" forState:UIControlStateNormal];
    [back setTitleColor:PM_BLUE forState:UIControlStateNormal];
    back.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [back addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    back.translatesAutoresizingMaskIntoConstraints = NO;

    self.titleLabel = PMLabelText(@"", 16, PM_INK, UIFontWeightHeavy);
    self.titleLabel.textAlignment = NSTextAlignmentCenter;

    UIView *nav = [[UIView alloc] init];
    nav.translatesAutoresizingMaskIntoConstraints = NO;
    [nav addSubview:back];
    [nav addSubview:self.titleLabel];
    [NSLayoutConstraint activateConstraints:@[
        [back.leadingAnchor constraintEqualToAnchor:nav.leadingAnchor constant:18],
        [back.centerYAnchor constraintEqualToAnchor:nav.centerYAnchor],
        [self.titleLabel.centerXAnchor constraintEqualToAnchor:nav.centerXAnchor],
        [self.titleLabel.centerYAnchor constraintEqualToAnchor:nav.centerYAnchor],
        [self.titleLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:back.trailingAnchor constant:6],
        [nav.heightAnchor constraintEqualToConstant:44],
    ]];
    [self.view addSubview:nav];

    self.stepsBox = [[UIView alloc] init];
    self.stepsBox.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.stepsBox];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.alwaysBounceVertical = YES;
    self.scroll = scroll;
    [self.view addSubview:scroll];

    self.bodyStack = PMVStack(@[], 12);
    [scroll addSubview:self.bodyStack];

    UIView *foot = [[UIView alloc] init];
    foot.translatesAutoresizingMaskIntoConstraints = NO;
    foot.backgroundColor = PM_CARD;
    UIView *fline = PMHairline();
    [foot addSubview:fline];

    self.mainBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.mainBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.mainBtn setTitle:@"下一步" forState:UIControlStateNormal];
    [self.mainBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.mainBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightHeavy];
    self.mainBtn.backgroundColor = PM_BLUE;
    self.mainBtn.layer.cornerRadius = 14;
    [self.mainBtn addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
    [foot addSubview:self.mainBtn];
    [self.view addSubview:foot];

    [NSLayoutConstraint activateConstraints:@[
        [nav.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [nav.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [nav.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [self.stepsBox.topAnchor constraintEqualToAnchor:nav.bottomAnchor],
        [self.stepsBox.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.stepsBox.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.stepsBox.heightAnchor constraintEqualToConstant:56],

        [scroll.topAnchor constraintEqualToAnchor:self.stepsBox.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:foot.topAnchor],

        [self.bodyStack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:4],
        [self.bodyStack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:18],
        [self.bodyStack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-18],
        [self.bodyStack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-18],
        [self.bodyStack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-36],

        [fline.topAnchor constraintEqualToAnchor:foot.topAnchor],
        [fline.leadingAnchor constraintEqualToAnchor:foot.leadingAnchor],
        [fline.trailingAnchor constraintEqualToAnchor:foot.trailingAnchor],

        [foot.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [foot.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [foot.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.mainBtn.topAnchor constraintEqualToAnchor:foot.topAnchor constant:12],
        [self.mainBtn.leadingAnchor constraintEqualToAnchor:foot.leadingAnchor constant:18],
        [self.mainBtn.trailingAnchor constraintEqualToAnchor:foot.trailingAnchor constant:-18],
        [self.mainBtn.heightAnchor constraintEqualToConstant:50],
        [self.mainBtn.bottomAnchor constraintEqualToAnchor:foot.safeAreaLayoutGuide.bottomAnchor constant:-12],
    ]];
}

- (void)close {
    [self.flashTimer invalidate];
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark 步骤

- (NSArray<NSString *> *)stepTitles {
    return @[ @"网络通道", @"写入卡槽", @"刷入配置", @"重启验证" ];
}

- (void)renderSteps {
    [self.stepsBox.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];

    NSArray *titles = [self stepTitles];
    NSMutableArray *cols = [NSMutableArray array];
    NSMutableArray *dots = [NSMutableArray array];

    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        BOOL done = (i < self.step);
        BOOL act = (i == self.step);

        UILabel *dot = PMLabelText(done ? @"✓" : [NSString stringWithFormat:@"%ld", (long)(i + 1)],
                                   11, [UIColor whiteColor], UIFontWeightBold);
        dot.textAlignment = NSTextAlignmentCenter;
        dot.backgroundColor = done ? PM_GREEN : (act ? PM_BLUE : PMHex(0xE3E3E8));
        dot.layer.cornerRadius = 10;
        dot.layer.masksToBounds = YES;
        dot.translatesAutoresizingMaskIntoConstraints = NO;
        [dot.widthAnchor constraintEqualToConstant:20].active = YES;
        [dot.heightAnchor constraintEqualToConstant:20].active = YES;
        [dots addObject:dot];

        UILabel *lab = PMLabelText(titles[i], 10, act ? PM_BLUE : PM_SUB, act ? UIFontWeightBold : UIFontWeightRegular);
        lab.textAlignment = NSTextAlignmentCenter;

        UIStackView *col = PMVStack(@[ dot, lab ], 5);
        col.alignment = UIStackViewAlignmentCenter;
        [cols addObject:col];
    }

    UIView *line = [[UIView alloc] init];
    line.backgroundColor = PMHex(0xE3E3E8);
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [self.stepsBox addSubview:line];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:cols];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.alignment = UIStackViewAlignmentTop;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.stepsBox addSubview:row];
    [self.stepsBox sendSubviewToBack:line];

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:self.stepsBox.topAnchor constant:4],
        [row.leadingAnchor constraintEqualToAnchor:self.stepsBox.leadingAnchor constant:16],
        [row.trailingAnchor constraintEqualToAnchor:self.stepsBox.trailingAnchor constant:-16],
        [row.heightAnchor constraintEqualToConstant:48],

        [line.centerYAnchor constraintEqualToAnchor:[dots[0] centerYAnchor]],
        [line.leadingAnchor constraintEqualToAnchor:self.stepsBox.leadingAnchor constant:52],
        [line.trailingAnchor constraintEqualToAnchor:self.stepsBox.trailingAnchor constant:-52],
        [line.heightAnchor constraintEqualToConstant:2],
    ]];
}

- (void)clearBody {
    for (UIView *v in self.bodyStack.arrangedSubviews.copy) {
        [self.bodyStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
}

- (void)renderStep {
    self.titleLabel.text = [NSString stringWithFormat:@"%@ 5G · %@",
                            self.op.name,
                            self.initialMode == 1 ? @"强刷" : @"一键刷入"];
    [self renderSteps];
    [self clearBody];

    [self.mainBtn setTitle:@"下一步" forState:UIControlStateNormal];
    self.mainBtn.enabled = YES;
    self.mainBtn.backgroundColor = PM_BLUE;
    self.flashing = NO;

    if (self.step == 0) {
        PMBoxView *b1 = [self boxWithTitle:@"① 确认网络通道" body:nil];
        [b1 add:PMLabelText(@"✓ 内置回环已连接", 13, PMHex(0x1C8F43), UIFontWeightBold)];
        [b1 add:[self kvRow:@"通道地址" value:@"10.7.0.1 : 49152" ok:NO]];
        [b1 add:[self kvRow:@"回退方案" value:@"外置 LocalDevVPN" ok:NO]];
        [b1 add:[self kvRow:@"配对状态" value:@"Keychain 已保存" ok:YES]];
        [self.bodyStack addArrangedSubview:b1];
        [self.bodyStack addArrangedSubview:[self plainBox:@"无需手动装 VPN、无需每次配对、无需关闭锁屏密码。"]];

    } else if (self.step == 1) {
        PMBoxView *b1 = [self boxWithTitle:@"② 选择写入卡槽"
                                      body:[NSString stringWithFormat:@"目标 PLMN：%@ · %@", self.op.plmn, self.op.name]];
        [b1 add:[self scopeSegmented]];
        [self.bodyStack addArrangedSubview:b1];
        [self.bodyStack addArrangedSubview:[self plainBox:@"⚠ 双卡写入时，两卡各自独立注册 IMS / VoNR，互不覆盖。"]];

    } else if (self.step == 2) {
        PMBoxView *b1 = [self boxWithTitle:[NSString stringWithFormat:@"③ 刷入 %@ 5G 整包", self.op.name]
                                      body:@"能力层全开 · 显示层保持原生"];
        self.bar = [[PMProgressBar alloc] init];
        self.bar.progress = 0;
        self.barHint = PMLabelText(@"准备写入 carrier bundle … 0%", 12, PMHex(0x1C8F43), UIFontWeightSemibold);
        [b1 add:self.bar];
        [b1 add:self.barHint];
        [self.bodyStack addArrangedSubview:b1];

        NSString *caps = [self.op.caps componentsJoinedByString:@" · "];
        [self.bodyStack addArrangedSubview:[self plainBox:[NSString stringWithFormat:@"%@ · 官方 InstallationProxy 整包安装", caps]]];

        [self.mainBtn setTitle:@"开始刷入" forState:UIControlStateNormal];
        self.mainBtn.backgroundColor = self.op.color;

    } else {
        PMBoxView *b1 = [self boxWithTitle:@"④ 重启并自动验证" body:nil];
        [b1 add:PMLabelText(@"✓ 重启后自动复检已保存配置", 13, PMHex(0x1C8F43), UIFontWeightBold)];
        [b1 add:[self kvRow:@"关于本机运营商" value:[NSString stringWithFormat:@"保持原生（%@）", self.op.name] ok:YES]];
        [b1 add:[self kvRow:@"5G / 电话" value:@"已启用" ok:YES]];
        [b1 add:[self kvRow:@"失败自动恢复" value:@"回执回滚" ok:NO]];
        [self.bodyStack addArrangedSubview:b1];
        [self.bodyStack addArrangedSubview:[self plainBox:@"重启后解锁一次，App 由后台任务拉起校验，无需手动干预。"]];

        [self.mainBtn setTitle:@"完成" forState:UIControlStateNormal];
        self.mainBtn.backgroundColor = PM_GREEN;
    }
}

- (PMBoxView *)boxWithTitle:(NSString *)title body:(NSString *)body {
    PMBoxView *card = [[PMBoxView alloc] init];
    [card add:PMLabelText(title, 15, PM_INK, UIFontWeightBold)];
    if (body.length > 0) {
        UILabel *p = PMLabelText(body, 12.5, PM_SUB, UIFontWeightRegular);
        [card add:p];
    }
    return card;
}

- (UIView *)plainBox:(NSString *)text {
    UIView *card = PMCardView();
    UILabel *p = PMLabelText(text, 12.5, PM_SUB, UIFontWeightRegular);
    p.numberOfLines = 0;
    PMPad(card, p, UIEdgeInsetsMake(14, 16, 14, 16));
    return card;
}

- (UIView *)kvRow:(NSString *)k value:(NSString *)v ok:(BOOL)ok {
    UILabel *kl = PMLabelText(k, 12, PM_SUB, UIFontWeightRegular);
    UILabel *vl = PMLabelText(v, 12, ok ? PMHex(0x1C8F43) : PM_INK, UIFontWeightBold);
    vl.textAlignment = NSTextAlignmentRight;
    vl.numberOfLines = 1;
    [vl setContentCompressionResistancePriority:UILayoutPriorityRequired - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIView *spacer = [[UIView alloc] init];
    [spacer setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = PMHStack(@[ kl, spacer, vl ], 8);
    UIView *line = PMHairline();
    return PMVStack(@[ row, line ], 4);
}

- (UIView *)scopeSegmented {
    NSArray *titles = @[ @"仅卡 1", @"仅卡 2", @"双卡同时" ];
    NSMutableArray *btns = [NSMutableArray array];
    for (NSString *t in titles) {
        UILabel *l = PMLabelText(t, 12, PM_SUB, UIFontWeightBold);
        l.textAlignment = NSTextAlignmentCenter;
        [btns addObject:l];
    }
    ((UILabel *)btns[2]).textColor = PM_BLUE;
    ((UILabel *)btns[2]).backgroundColor = PM_CARD;

    UIStackView *seg = [[UIStackView alloc] initWithArrangedSubviews:btns];
    seg.axis = UILayoutConstraintAxisHorizontal;
    seg.distribution = UIStackViewDistributionFillEqually;
    seg.backgroundColor = PMHex(0xE9E9EE);
    seg.layer.cornerRadius = 12;
    seg.layoutMargins = UIEdgeInsetsMake(3, 3, 3, 3);
    seg.layoutMarginsRelativeArrangement = YES;
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    [seg.heightAnchor constraintEqualToConstant:38].active = YES;
    return seg;
}

#pragma mark 交互

- (void)nextTapped {
    if (self.step == 2) {
        if (self.flashing) return;
        if (self.bar.progress >= 1.0) {
            self.step += 1;
            [self renderStep];
            return;
        }
        [self startFlash];
        return;
    }
    if (self.step == 3) {
        [self close];
        return;
    }
    self.step += 1;
    [self renderStep];
}

- (void)startFlash {
    self.flashing = YES;
    self.mainBtn.enabled = NO;
    [self.mainBtn setTitle:@"刷入中…" forState:UIControlStateNormal];
    self.mainBtn.backgroundColor = PMHex(0xB9D9F7);

    __block CGFloat p = 0;
    __weak typeof(self) weakSelf = self;
    self.flashTimer = [NSTimer scheduledTimerWithTimeInterval:0.06 repeats:YES block:^(NSTimer *t) {
        typeof(self) s = weakSelf;
        if (!s) { [t invalidate]; return; }
        p += 2.5;
        if (p >= 100) {
            p = 100;
            [t invalidate];
            s.bar.progress = 1;
            s.barHint.text = @"写入完成 · 待重启生效 100%";
            s.mainBtn.enabled = YES;
            s.mainBtn.backgroundColor = PM_GREEN;
            [s.mainBtn setTitle:@"下一步" forState:UIControlStateNormal];
            s.flashing = NO;
        } else {
            s.bar.progress = p / 100.0;
            s.barHint.text = [NSString stringWithFormat:@"正在写入 carrier bundle … %d%%", (int)p];
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.flashTimer forMode:NSRunLoopCommonModes];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDarkContent;
}

@end
