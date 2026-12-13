#import "PMHomeViewController.h"
#import "PMCommon.h"

static UIView *PMBox(NSArray *items, CGFloat spacing) {
    UIView *card = PMCardView();
    PMPad(card, PMVStack(items, spacing), UIEdgeInsetsMake(14, 16, 14, 16));
    return card;
}

static UIView *PMHeadRow(NSString *title, NSString *trailing, UIColor *trailColor) {
    UILabel *t = PMLabelText(title, 13, PM_SUB, UIFontWeightBold);
    UILabel *r = PMLabelText(trailing ?: @"", 11, trailColor ?: PM_SUB, UIFontWeightSemibold);
    r.textAlignment = NSTextAlignmentRight;
    UIView *spacer = [[UIView alloc] init];
    [spacer setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    return PMHStack(@[ t, spacer, r ], 8);
}

@interface PMForceViewController ()
@property (nonatomic, strong) UITextField *codeField;
@property (nonatomic, strong) NSMutableArray<UILabel *> *slotViews;
@property (nonatomic, assign) NSInteger slot;
@property (nonatomic, strong) UILabel *warnHint;
@end

@implementation PMForceViewController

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
    self.slot = 2;
    self.slotViews = [NSMutableArray array];

    [self buildChrome];
}

- (void)buildChrome {
    // 导航
    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    [back setTitle:@"‹ 返回" forState:UIControlStateNormal];
    [back setTitleColor:PM_BLUE forState:UIControlStateNormal];
    back.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [back addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    back.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *title = PMLabelText(@"强刷模式 · 高级", 16, PM_INK, UIFontWeightHeavy);
    UILabel *tag = PMPill(@"FORCE", PM_RED, [PM_RED colorWithAlphaComponent:0.12]);

    UIView *nav = [[UIView alloc] init];
    nav.translatesAutoresizingMaskIntoConstraints = NO;
    [nav addSubview:back];
    [nav addSubview:title];
    [nav addSubview:tag];
    [NSLayoutConstraint activateConstraints:@[
        [back.leadingAnchor constraintEqualToAnchor:nav.leadingAnchor constant:18],
        [back.centerYAnchor constraintEqualToAnchor:nav.centerYAnchor],
        [title.centerXAnchor constraintEqualToAnchor:nav.centerXAnchor],
        [title.centerYAnchor constraintEqualToAnchor:nav.centerYAnchor],
        [tag.trailingAnchor constraintEqualToAnchor:nav.trailingAnchor constant:-18],
        [tag.centerYAnchor constraintEqualToAnchor:nav.centerYAnchor],
        [tag.leadingAnchor constraintGreaterThanOrEqualToAnchor:title.trailingAnchor constant:8],
        [nav.heightAnchor constraintEqualToConstant:44],
    ]];
    [self.view addSubview:nav];

    // 底部
    UIView *foot = [[UIView alloc] init];
    foot.translatesAutoresizingMaskIntoConstraints = NO;
    foot.backgroundColor = PM_CARD;
    UIView *fline = PMHairline();
    [foot addSubview:fline];

    UIButton *run = [UIButton buttonWithType:UIButtonTypeSystem];
    run.translatesAutoresizingMaskIntoConstraints = NO;
    [run setTitle:@"强制刷入" forState:UIControlStateNormal];
    [run setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    run.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightHeavy];
    run.backgroundColor = PM_RED;
    run.layer.cornerRadius = 14;
    [run addTarget:self action:@selector(runTapped) forControlEvents:UIControlEventTouchUpInside];
    [foot addSubview:run];
    [self.view addSubview:foot];

    // 滚动
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = PMVStack(@[], 11);
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [nav.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [nav.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [nav.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [scroll.topAnchor constraintEqualToAnchor:nav.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:foot.topAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:4],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-18],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-36],

        [fline.topAnchor constraintEqualToAnchor:foot.topAnchor],
        [fline.leadingAnchor constraintEqualToAnchor:foot.leadingAnchor],
        [fline.trailingAnchor constraintEqualToAnchor:foot.trailingAnchor],

        [foot.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [foot.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [foot.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [run.topAnchor constraintEqualToAnchor:foot.topAnchor constant:12],
        [run.leadingAnchor constraintEqualToAnchor:foot.leadingAnchor constant:18],
        [run.trailingAnchor constraintEqualToAnchor:foot.trailingAnchor constant:-18],
        [run.heightAnchor constraintEqualToConstant:50],
        [run.bottomAnchor constraintEqualToAnchor:foot.safeAreaLayoutGuide.bottomAnchor constant:-12],
    ]];

    // 1. 系统版本
    UIView *verCard = PMBox(@[
        PMHeadRow(@"系统版本支持", @"27.0–27.21 已实测", PM_GREEN),
        [self versionRow],
    ], 10);
    [stack addArrangedSubview:verCard];

    // 2. 目标配置文件
    UILabel *bundleName = PMLabelText(@"CarrierLab · 5G 整包", 13, PM_INK, UIFontWeightBold);
    UILabel *bundleSub = PMLabelText([NSString stringWithFormat:@"carrier bundle · %@", self.op.plmn ?: @"46011"], 10.5, PM_SUB, UIFontWeightRegular);
    UILabel *change = PMLabelText(@"更换 ▸", 12, PM_BLUE, UIFontWeightBold);
    UIView *bundleRow = PMHStack(@[ PMVStack(@[ bundleName, bundleSub ], 2), [UIView new], change ], 8);
    UIView *bundleCard = PMBox(@[ PMHeadRow(@"目标配置文件", nil, nil), bundleRow ], 10);
    [stack addArrangedSubview:bundleCard];

    // 3. 自定义代码
    self.codeField = [[UITextField alloc] init];
    self.codeField.translatesAutoresizingMaskIntoConstraints = NO;
    self.codeField.placeholder = @"输入 MCC/MNC，如 46011";
    self.codeField.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.codeField.textColor = PM_INK;
    self.codeField.keyboardType = UIKeyboardTypeNumberPad;
    self.codeField.backgroundColor = PMHex(0xF7F7FA);
    self.codeField.layer.cornerRadius = 10;
    self.codeField.layer.borderWidth = 1;
    self.codeField.layer.borderColor = PM_LINE.CGColor;
    self.codeField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 1)];
    self.codeField.leftViewMode = UITextFieldViewModeAlways;
    [self.codeField.heightAnchor constraintEqualToConstant:38].active = YES;
    [stack addArrangedSubview:PMBox(@[ PMHeadRow(@"自定义运营商代码（可选）", nil, nil), self.codeField ], 9)];

    // 4. 写入卡槽
    NSArray *slots = @[ @"仅卡 1", @"仅卡 2", @"双卡" ];
    NSMutableArray *slotBtns = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)slots.count; i++) {
        UILabel *l = PMLabelText(slots[i], 12, PM_SUB, UIFontWeightBold);
        l.textAlignment = NSTextAlignmentCenter;
        l.backgroundColor = PMHex(0xF7F7FA);
        l.layer.cornerRadius = 10;
        l.layer.masksToBounds = YES;
        l.userInteractionEnabled = YES;
        l.tag = i;
        [l.heightAnchor constraintEqualToConstant:36].active = YES;
        [l addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(slotTapped:)]];
        [slotBtns addObject:l];
        [self.slotViews addObject:l];
    }
    UIStackView *slotRow = [[UIStackView alloc] initWithArrangedSubviews:slotBtns];
    slotRow.axis = UILayoutConstraintAxisHorizontal;
    slotRow.spacing = 8;
    slotRow.distribution = UIStackViewDistributionFillEqually;
    slotRow.translatesAutoresizingMaskIntoConstraints = NO;
    [stack addArrangedSubview:PMBox(@[ PMHeadRow(@"写入卡槽", nil, nil), slotRow ], 9)];
    [self styleSlots];

    // 5. 强制选项
    UIView *opts = PMBox(@[
        PMHeadRow(@"强制选项", nil, nil),
        [self switchRow:@"忽略系统版本检查" on:YES],
        [self switchRow:@"忽略 SIM 识别（空白卡强刷）" on:YES],
        [self switchRow:@"覆盖已存在的配置文件" on:NO],
        [self switchRow:@"静默模式（不跳激活）" on:NO],
    ], 8);
    [stack addArrangedSubview:opts];

    // 6. 风险
    UILabel *warnTitle = PMLabelText(@"⚠ 强刷风险告知", 12, PM_RED, UIFontWeightHeavy);
    UILabel *warn1 = PMLabelText(@"· 强刷绕过正常校验，可能导致无服务 / 通话异常；", 10.5, PMHex(0x9A5A5A), UIFontWeightRegular);
    UILabel *warn2 = PMLabelText(@"· 结果不明时请务必用「恢复出厂」回滚；", 10.5, PMHex(0x9A5A5A), UIFontWeightRegular);
    UILabel *warn3 = PMLabelText(@"· 双卡请确认卡槽对应关系，避免写错卡。", 10.5, PMHex(0x9A5A5A), UIFontWeightRegular);
    UIView *warnCard = [[UIView alloc] init];
    warnCard.translatesAutoresizingMaskIntoConstraints = NO;
    warnCard.backgroundColor = [PM_RED colorWithAlphaComponent:0.07];
    warnCard.layer.cornerRadius = 14;
    warnCard.layer.borderWidth = 1;
    warnCard.layer.borderColor = [PM_RED colorWithAlphaComponent:0.25].CGColor;
    PMPad(warnCard, PMVStack(@[ warnTitle, warn1, warn2, warn3 ], 4), UIEdgeInsetsMake(12, 13, 12, 13));
    [stack addArrangedSubview:warnCard];

    // 7. 安全
    UILabel *safeTitle = PMLabelText(@"✓ 安全保障", 12, PMHex(0x1C8F43), UIFontWeightHeavy);
    UILabel *safe1 = PMLabelText(@"· 写后回读校验，不一致自动提示恢复；", 10.5, PMHex(0x4A8A5F), UIFontWeightRegular);
    UILabel *safe2 = PMLabelText(@"· 每一步写回执，重启后自动复检；", 10.5, PMHex(0x4A8A5F), UIFontWeightRegular);
    UILabel *safe3 = PMLabelText(@"· 崩溃后可从回执恢复，不会变砖。", 10.5, PMHex(0x4A8A5F), UIFontWeightRegular);
    UIView *safeCard = [[UIView alloc] init];
    safeCard.translatesAutoresizingMaskIntoConstraints = NO;
    safeCard.backgroundColor = [PM_GREEN colorWithAlphaComponent:0.07];
    safeCard.layer.cornerRadius = 14;
    safeCard.layer.borderWidth = 1;
    safeCard.layer.borderColor = [PM_GREEN colorWithAlphaComponent:0.25].CGColor;
    PMPad(safeCard, PMVStack(@[ safeTitle, safe1, safe2, safe3 ], 4), UIEdgeInsetsMake(12, 13, 12, 13));
    [stack addArrangedSubview:safeCard];
}

- (UIView *)versionRow {
    NSArray *vers = @[ @"27.0", @"27.1", @"27.2", @"27.3" ];
    NSArray *notes = @[ @"✓ 实测", @"✓ 实测", @"待测", @"待测" ];
    NSMutableArray *cols = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)vers.count; i++) {
        BOOL ok = i < 2;
        UILabel *v = PMLabelText(vers[i], 12, ok ? PMHex(0x1C8F43) : PM_SUB, UIFontWeightBold);
        v.textAlignment = NSTextAlignmentCenter;
        UILabel *n = PMLabelText(notes[i], 9, ok ? PMHex(0x1C8F43) : PMHex(0xB0B0B6), UIFontWeightSemibold);
        n.textAlignment = NSTextAlignmentCenter;
        UIStackView *col = PMVStack(@[ v, n ], 2);
        col.alignment = UIStackViewAlignmentCenter;
        col.backgroundColor = ok ? [PM_GREEN colorWithAlphaComponent:0.10] : PMHex(0xF5F5F8);
        col.layer.cornerRadius = 10;
        col.layoutMargins = UIEdgeInsetsMake(8, 6, 8, 6);
        col.layoutMarginsRelativeArrangement = YES;
        [cols addObject:col];
    }
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:cols];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 6;
    row.distribution = UIStackViewDistributionFillEqually;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    return row;
}

- (UIView *)switchRow:(NSString *)title on:(BOOL)on {
    UILabel *l = PMLabelText(title, 12.5, PM_INK, UIFontWeightRegular);
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = on;
    sw.onTintColor = PM_RED;
    sw.transform = CGAffineTransformMakeScale(0.82, 0.82);
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *spacer = [[UIView alloc] init];
    [spacer setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = PMHStack(@[ l, spacer, sw ], 8);
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:32].active = YES;
    return row;
}

- (void)styleSlots {
    for (UILabel *l in self.slotViews) {
        BOOL sel = (l.tag == self.slot);
        l.textColor = sel ? PMHex(0x1C8F43) : PM_SUB;
        l.backgroundColor = sel ? [PM_GREEN colorWithAlphaComponent:0.10] : PMHex(0xF7F7FA);
        l.layer.borderWidth = sel ? 1.5 : 0;
        l.layer.borderColor = PM_GREEN.CGColor;
    }
}

- (void)slotTapped:(UITapGestureRecognizer *)g {
    self.slot = g.view.tag;
    [self styleSlots];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)runTapped {
    [self.view endEditing:YES];
    NSString *code = self.codeField.text.length > 0 ? self.codeField.text : (self.op.plmn ?: @"46011");
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认强制刷入？"
                                                              message:[NSString stringWithFormat:@"目标 %@ · %@\n将绕过系统校验，可能导致无服务。", code, self.op.name ?: @"中国电信"]
                                                       preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确认强刷" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        typeof(self) s = weakSelf;
        if (!s) return;
        PMToast(s.view, @"强刷 UI 已就绪，刷入逻辑下一步接入");
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDarkContent;
}

@end
