#import "PMHomeViewController.h"
#import "PMCommon.h"
#import <objc/runtime.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <fcntl.h>
#import <sys/select.h>
#import <errno.h>

@implementation PMOperator
@end

#pragma mark - 工具

static UILabel *PMCap(NSString *text, BOOL green) {
    UILabel *l = PMLabelText(text, 9, green ? PMHex(0x1C8F43) : PMHex(0x0A84FF), UIFontWeightBold);
    l.textAlignment = NSTextAlignmentCenter;
    l.backgroundColor = green ? [PM_GREEN colorWithAlphaComponent:0.12] : [PM_BLUE colorWithAlphaComponent:0.10];
    l.layer.cornerRadius = 6;
    l.layer.masksToBounds = YES;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [l.heightAnchor constraintEqualToConstant:16],
        [l.widthAnchor constraintGreaterThanOrEqualToConstant:[text sizeWithAttributes:@{NSFontAttributeName : l.font}].width + 12],
    ]];
    return l;
}

static UIStackView *PMVStackOld(NSArray *views, CGFloat spacing) {
    return PMVStack(views, spacing);
}

static UIStackView *PMHStackOld(NSArray *views, CGFloat spacing) {
    return PMHStack(views, spacing);
}

// 占位：布局辅助函数已上移至 PMCommon
void PMToast(UIView *host, NSString *text) {
    UIView *box = [[UIView alloc] init];
    box.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.82];
    box.layer.cornerRadius = 12;
    box.alpha = 0;
    box.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:box];

    UILabel *l = PMLabelText(text, 13, [UIColor whiteColor], UIFontWeightSemibold);
    l.textAlignment = NSTextAlignmentCenter;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:l];

    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:host.centerYAnchor],
        [box.widthAnchor constraintLessThanOrEqualToAnchor:host.widthAnchor constant:-48],
        [l.topAnchor constraintEqualToAnchor:box.topAnchor constant:12],
        [l.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-12],
        [l.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:18],
        [l.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-18],
    ]];

    [UIView animateWithDuration:0.18 animations:^{ box.alpha = 1; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.25 animations:^{ box.alpha = 0; } completion:^(BOOL finished) {
            [box removeFromSuperview];
        }];
    });
}

#pragma mark - 回环探测

static BOOL PMTCPProbe(const char *host, uint16_t port, NSTimeInterval timeout) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    int flags = fcntl(fd, F_GETFL, 0);
    fcntl(fd, F_SETFL, flags | O_NONBLOCK);

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    if (inet_pton(AF_INET, host, &addr.sin_addr) != 1) { close(fd); return NO; }

    int r = connect(fd, (struct sockaddr *)&addr, sizeof(addr));
    if (r == 0) { close(fd); return YES; }
    if (errno != EINPROGRESS) { close(fd); return NO; }

    fd_set wfds;
    FD_ZERO(&wfds);
    FD_SET(fd, &wfds);
    struct timeval tv;
    tv.tv_sec = (int)timeout;
    tv.tv_usec = (int)((timeout - (int)timeout) * 1000000);
    r = select(fd + 1, NULL, &wfds, NULL, &tv);
    BOOL ok = NO;
    if (r > 0) {
        int err = 0;
        socklen_t len = sizeof(err);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len) == 0 && err == 0) ok = YES;
    }
    close(fd);
    return ok;
}

@interface PMHomeViewController ()
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UILabel *tunnelBadge;
@property (nonatomic, strong) UIButton *inBtn;
@property (nonatomic, strong) UIButton *outBtn;
@property (nonatomic, strong) UILabel *probeHint;
@property (nonatomic, strong) NSArray<PMOperator *> *operators;
@property (nonatomic, assign) BOOL usingInner;
@property (nonatomic, assign) NSInteger scope; // 0 卡1 1 卡2 2 双卡
@property (nonatomic, strong) NSArray<UIButton *> *scopeButtons;
@property (nonatomic, strong) NSArray<PMOperator *> *pending;
@end

@implementation PMHomeViewController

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
    self.usingInner = YES;
    self.scope = 2;

    PMOperator *tele = [PMOperator new];
    tele.name = @"中国电信"; tele.shortName = @"电"; tele.plmn = @"46011";
    tele.note = @"USIM 主用 · 含 VoNR"; tele.color = PM_TELECOM;
    tele.caps = @[ @"5G SA", @"VoNR", @"VoWiFi" ];

    PMOperator *cmcc = [PMOperator new];
    cmcc.name = @"中国移动"; cmcc.shortName = @"移"; cmcc.plmn = @"46000";
    cmcc.note = @"含 46002/07/08"; cmcc.color = PM_MOBILE;
    cmcc.caps = @[ @"5G SA", @"VoNR", @"VoWiFi" ];

    PMOperator *uni = [PMOperator new];
    uni.name = @"中国联通"; uni.shortName = @"联"; uni.plmn = @"46001";
    uni.note = @"含 46006/09"; uni.color = PM_UNICOM;
    uni.caps = @[ @"5G SA", @"VoNR", @"VoWiFi" ];

    PMOperator *cbn = [PMOperator new];
    cbn.name = @"中国广电"; cbn.shortName = @"广"; cbn.plmn = @"46015";
    cbn.note = @"192 号段"; cbn.color = PM_BROADCAST;
    cbn.caps = @[ @"5G SA", @"VoNR" ];

    self.operators = @[ tele, cmcc, uni, cbn ];

    [self buildUI];
    [self refreshProbe];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshProbe];
}

#pragma mark - 构建

- (void)buildUI {
    // 顶部导航
    UILabel *title = PMLabelText(@"18PM5G", 23, PM_INK, UIFontWeightHeavy);
    UILabel *ver = PMPill(@"2.0 · 四网原生5G", PM_SUB, PM_CARD);
    ver.layer.borderWidth = 1;
    ver.layer.borderColor = PM_LINE.CGColor;

    UIView *top = [[UIView alloc] init];
    top.translatesAutoresizingMaskIntoConstraints = NO;
    [top addSubview:title];
    [top addSubview:ver];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:top.leadingAnchor constant:20],
        [title.centerYAnchor constraintEqualToAnchor:top.centerYAnchor],
        [ver.trailingAnchor constraintEqualToAnchor:top.trailingAnchor constant:-20],
        [ver.centerYAnchor constraintEqualToAnchor:top.centerYAnchor],
        [ver.leadingAnchor constraintGreaterThanOrEqualToAnchor:title.trailingAnchor constant:8],
        [top.heightAnchor constraintEqualToConstant:52],
    ]];
    [self.view addSubview:top];

    // 底部 tabbar
    UIView *tabBar = [self buildTabBar];
    [self.view addSubview:tabBar];

    // 滚动区
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.alwaysBounceVertical = YES;
    scroll.contentInset = UIEdgeInsetsMake(0, 0, 16, 0);
    self.scroll = scroll;
    [self.view addSubview:scroll];

    UIStackView *stack = PMVStack(@[], 12);
    self.stack = stack;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [top.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [top.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [top.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [scroll.topAnchor constraintEqualToAnchor:top.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:tabBar.topAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],

        [tabBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [tabBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [tabBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    [stack addArrangedSubview:[self buildTunnelCard]];
    [stack addArrangedSubview:[self buildSimCard]];
    [stack addArrangedSubview:[self buildScopeCard]];

    // 段落标题
    UILabel *secTitle = PMLabelText(@"原生 5G · 国内四网", 13, PM_SUB, UIFontWeightHeavy);
    UILabel *secSub = PMLabelText(@"能力层全开 · 显示层保持原生", 10, PMHex(0xB0B0B6), UIFontWeightSemibold);
    secSub.textAlignment = NSTextAlignmentRight;
    UIView *secRow = [[UIView alloc] init];
    secRow.translatesAutoresizingMaskIntoConstraints = NO;
    [secRow addSubview:secTitle];
    [secRow addSubview:secSub];
    [NSLayoutConstraint activateConstraints:@[
        [secTitle.leadingAnchor constraintEqualToAnchor:secRow.leadingAnchor constant:4],
        [secTitle.centerYAnchor constraintEqualToAnchor:secRow.centerYAnchor],
        [secSub.trailingAnchor constraintEqualToAnchor:secRow.trailingAnchor constant:-4],
        [secSub.centerYAnchor constraintEqualToAnchor:secRow.centerYAnchor],
        [secSub.leadingAnchor constraintGreaterThanOrEqualToAnchor:secTitle.trailingAnchor constant:8],
        [secRow.heightAnchor constraintEqualToConstant:28],
    ]];
    UIView *secWrap = [[UIView alloc] init];
    secWrap.translatesAutoresizingMaskIntoConstraints = NO;
    [secWrap addSubview:secRow];
    [NSLayoutConstraint activateConstraints:@[
        [secRow.topAnchor constraintEqualToAnchor:secWrap.topAnchor constant:6],
        [secRow.leadingAnchor constraintEqualToAnchor:secWrap.leadingAnchor],
        [secRow.trailingAnchor constraintEqualToAnchor:secWrap.trailingAnchor],
        [secRow.bottomAnchor constraintEqualToAnchor:secWrap.bottomAnchor],
    ]];
    [stack addArrangedSubview:secWrap];

    for (PMOperator *op in self.operators) {
        [stack addArrangedSubview:[self buildOperatorRow:op]];
    }

    [stack addArrangedSubview:[self buildESIMCard]];
    [stack addArrangedSubview:[self buildForceEntry]];
}

- (CGFloat)bottomInset {
    UIWindow *w = self.view.window ?: UIApplication.sharedApplication.windows.firstObject;
    return w ? MAX(w.safeAreaInsets.bottom, 0) : 0;
}

- (UIView *)buildTabBar {
    UIView *bar = [[UIView alloc] init];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.backgroundColor = [PM_CARD colorWithAlphaComponent:0.96];
    UIView *line = PMHairline();
    [bar addSubview:line];
    [NSLayoutConstraint activateConstraints:@[
        [line.topAnchor constraintEqualToAnchor:bar.topAnchor],
        [line.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
    ]];

    NSArray *items = @[
        @[ @"⚡", @"一键", @YES ],
        @[ @"📚", @"配置库", @NO ],
        @[ @"🩺", @"诊断", @NO ],
        @[ @"👤", @"我的", @NO ],
    ];
    NSMutableArray *cols = [NSMutableArray array];
    for (NSArray *it in items) {
        BOOL sel = [it[2] boolValue];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.translatesAutoresizingMaskIntoConstraints = NO;
        b.tag = [items indexOfObject:it];
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.alignment = NSTextAlignmentCenter;
        ps.lineSpacing = 2;
        NSAttributedString *as = [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\n%@", it[0], it[1]]
                                                                attributes:@{
                                                                    NSFontAttributeName : [UIFont systemFontOfSize:10 weight:sel ? UIFontWeightBold : UIFontWeightMedium],
                                                                    NSForegroundColorAttributeName : sel ? PM_BLUE : PM_SUB,
                                                                    NSParagraphStyleAttributeName : ps,
                                                                }];
        [b setAttributedTitle:as forState:UIControlStateNormal];
        b.titleLabel.numberOfLines = 2;
        b.titleLabel.textAlignment = NSTextAlignmentCenter;
        if (!sel) {
            [b addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        }
        [cols addObject:b];
    }
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:cols];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.alignment = UIStackViewAlignmentTop;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:bar.topAnchor constant:8],
        [row.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [row.heightAnchor constraintEqualToConstant:46],
        [row.bottomAnchor constraintEqualToAnchor:bar.safeAreaLayoutGuide.bottomAnchor constant:-6],
    ]];
    return bar;
}

- (void)tabTapped:(UIButton *)sender {
    if (sender.tag == 3) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"我的"
                                                                   message:@"18PM5G 2.0 · UI 叠加层"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
        [ac addAction:[UIAlertAction actionWithTitle:@"返回原版界面" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self dismissViewControllerAnimated:YES completion:nil];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        ac.popoverPresentationController.sourceView = sender;
        ac.popoverPresentationController.sourceRect = sender.bounds;
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    NSString *t = sender.titleLabel.text ?: @"";
    NSString *name = [[t componentsSeparatedByString:@"\n"] lastObject];
    if (name.length == 0) name = @"功能";
    PMToast(self.view, [NSString stringWithFormat:@"%@ · UI 已完成，功能下一步接入", name]);
}

#pragma mark 通道卡

- (UIView *)buildTunnelCard {
    UIView *card = PMCardView();
    self.tunnelBadge = PMPill(@"● 连接中…", PMHex(0x1C8F43), [PM_GREEN colorWithAlphaComponent:0.14]);
    UIView *header = PMCardHeader(@"网络通道 · 回环", nil, nil, nil);

    // 将 badge 换成可变实例
    UIStackView *hrow = [[UIStackView alloc] initWithArrangedSubviews:@[
        PMLabelText(@"网络通道 · 回环", 13, PM_SUB, UIFontWeightBold),
        [UIView new],
        self.tunnelBadge,
    ]];
    hrow.axis = UILayoutConstraintAxisHorizontal;
    hrow.alignment = UIStackViewAlignmentCenter;
    hrow.spacing = 8;
    hrow.translatesAutoresizingMaskIntoConstraints = NO;
    (void)header;

    self.inBtn = [self tunnelOption:@"🔁" title:@"内置回环" selected:YES];
    self.outBtn = [self tunnelOption:@"🌐" title:@"外置 VPN" selected:NO];
    self.inBtn.tag = 0; self.outBtn.tag = 1;
    [self.inBtn addTarget:self action:@selector(tunnelChosen:) forControlEvents:UIControlEventTouchUpInside];
    [self.outBtn addTarget:self action:@selector(tunnelChosen:) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *opts = [[UIStackView alloc] initWithArrangedSubviews:@[ self.inBtn, self.outBtn ]];
    opts.axis = UILayoutConstraintAxisHorizontal;
    opts.spacing = 8;
    opts.distribution = UIStackViewDistributionFillEqually;
    opts.translatesAutoresizingMaskIntoConstraints = NO;

    self.probeHint = PMLabelText(@"目标 10.7.0.1:49152 · 自动回退外置", 11, PM_SUB, UIFontWeightRegular);
    UIButton *connect = [UIButton buttonWithType:UIButtonTypeSystem];
    [connect setTitle:@"一键连接" forState:UIControlStateNormal];
    [connect setTitleColor:PM_BLUE forState:UIControlStateNormal];
    connect.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    [connect addTarget:self action:@selector(connectTapped) forControlEvents:UIControlEventTouchUpInside];
    connect.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *foot = [[UIView alloc] init];
    foot.translatesAutoresizingMaskIntoConstraints = NO;
    [foot addSubview:self.probeHint];
    [foot addSubview:connect];
    [NSLayoutConstraint activateConstraints:@[
        [self.probeHint.leadingAnchor constraintEqualToAnchor:foot.leadingAnchor],
        [self.probeHint.centerYAnchor constraintEqualToAnchor:foot.centerYAnchor],
        [connect.trailingAnchor constraintEqualToAnchor:foot.trailingAnchor],
        [connect.centerYAnchor constraintEqualToAnchor:foot.centerYAnchor],
        [connect.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.probeHint.trailingAnchor constant:6],
        [foot.heightAnchor constraintEqualToConstant:22],
    ]];

    UIStackView *inner = PMVStack(@[ hrow, opts, foot ], 10);
    PMPad(card, inner, UIEdgeInsetsMake(14, 16, 14, 16));
    return card;
}

- (UIButton *)tunnelOption:(NSString *)icon title:(NSString *)title selected:(BOOL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    b.layer.cornerRadius = 13;
    b.layer.borderWidth = 1.5;
    b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [b setTitle:[NSString stringWithFormat:@"%@  %@", icon, title] forState:UIControlStateNormal];
    [self styleTunnel:b selected:sel];
    [b.heightAnchor constraintEqualToConstant:52].active = YES;
    return b;
}

- (void)styleTunnel:(UIButton *)b selected:(BOOL)sel {
    b.layer.borderColor = (sel ? PM_BLUE : PM_LINE).CGColor;
    b.backgroundColor = sel ? [PM_BLUE colorWithAlphaComponent:0.08] : PMHex(0xFBFBFD);
    [b setTitleColor:(sel ? PM_BLUE : PM_SUB) forState:UIControlStateNormal];
}

- (void)tunnelChosen:(UIButton *)sender {
    self.usingInner = (sender.tag == 0);
    [self styleTunnel:self.inBtn selected:self.usingInner];
    [self styleTunnel:self.outBtn selected:!self.usingInner];
    [self refreshProbe];
}

- (void)connectTapped {
    [self refreshProbe];
    PMToast(self.view, self.usingInner ? @"正在探测内置回环 10.7.0.1:49152" : @"正在探测外置 VPN 通道");
}

- (void)refreshProbe {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL ok = PMTCPProbe("10.7.0.1", 49152, 1.6);
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) self_ = weakSelf;
            if (!self_) return;
            if (ok) {
                self_.tunnelBadge.text = self_.usingInner ? @"● 内置回环已连" : @"● 外置VPN已连";
                self_.tunnelBadge.textColor = PMHex(0x1C8F43);
                self_.tunnelBadge.backgroundColor = [PM_GREEN colorWithAlphaComponent:0.14];
                self_.probeHint.text = @"目标 10.7.0.1:49152 · 通道在线";
            } else {
                self_.tunnelBadge.text = @"● 未连接";
                self_.tunnelBadge.textColor = PMHex(0xC77C00);
                self_.tunnelBadge.backgroundColor = [PMHex(0xE07B12) colorWithAlphaComponent:0.14];
                self_.probeHint.text = @"目标 10.7.0.1:49152 · 未探测到通道";
            }
        });
    });
}

#pragma mark 卡槽卡

- (UIView *)buildSimCard {
    UIView *card = PMCardView();
    UIView *header = PMCardHeader(@"卡槽识别",
                                  @"双卡就绪",
                                  PM_SUB,
                                  [PM_SUB colorWithAlphaComponent:0.14]);

    UIView *chip1 = [self simChip:@"卡 1 · 主卡" name:@"中国电信" plmn:@"46011 · 已识别" empty:NO];
    UIView *chip2 = [self simChip:@"卡 2 · 副卡" name:@"中国移动" plmn:@"46000 · 已识别" empty:NO];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[ chip1, chip2 ]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 10;
    row.distribution = UIStackViewDistributionFillEqually;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    PMPad(card, PMVStack(@[ header, row ], 10), UIEdgeInsetsMake(14, 16, 14, 16));
    return card;
}

- (UIView *)simChip:(NSString *)lab name:(NSString *)name plmn:(NSString *)plmn empty:(BOOL)empty {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.layer.cornerRadius = 14;
    v.layer.masksToBounds = YES;
    v.backgroundColor = empty ? PMHex(0xECECF1) : PMHex(0x242426);
    UIColor *txt = empty ? PMHex(0xA0A0A8) : [UIColor whiteColor];
    UILabel *l1 = PMLabelText(lab, 10, [txt colorWithAlphaComponent:0.7], UIFontWeightRegular);
    UILabel *l2 = PMLabelText(name, 14, txt, UIFontWeightBold);
    UILabel *l3 = PMLabelText(plmn, 10, [txt colorWithAlphaComponent:0.65], UIFontWeightRegular);

    UIStackView *s = PMVStack(@[ l1, l2, l3 ], 3);
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [v addSubview:s];
    [NSLayoutConstraint activateConstraints:@[
        [s.topAnchor constraintEqualToAnchor:v.topAnchor constant:11],
        [s.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:12],
        [s.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-12],
        [s.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-11],
    ]];
    return v;
}

#pragma mark 写入范围

- (UIView *)buildScopeCard {
    UIView *card = PMCardView();
    UIView *header = PMCardHeader(@"写入范围", nil, nil, nil);

    NSArray *titles = @[ @"仅卡 1", @"仅卡 2", @"双卡同时" ];
    NSMutableArray *btns = [NSMutableArray array];
    for (NSInteger i = 0; i < titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.translatesAutoresizingMaskIntoConstraints = NO;
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
        b.tag = i;
        b.layer.cornerRadius = 9;
        [b.heightAnchor constraintEqualToConstant:32].active = YES;
        [b addTarget:self action:@selector(scopeTapped:) forControlEvents:UIControlEventTouchUpInside];
        [btns addObject:b];
    }
    self.scopeButtons = btns;
    UIStackView *seg = [[UIStackView alloc] initWithArrangedSubviews:btns];
    seg.axis = UILayoutConstraintAxisHorizontal;
    seg.spacing = 2;
    seg.distribution = UIStackViewDistributionFillEqually;
    seg.backgroundColor = PMHex(0xE9E9EE);
    seg.layer.cornerRadius = 12;
    seg.layoutMargins = UIEdgeInsetsMake(3, 3, 3, 3);
    seg.layoutMarginsRelativeArrangement = YES;
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    [seg.heightAnchor constraintEqualToConstant:38].active = YES;

    [self styleScope];

    PMPad(card, PMVStack(@[ header, seg ], 8), UIEdgeInsetsMake(12, 14, 12, 14));
    return card;
}

- (void)styleScope {
    for (UIButton *b in self.scopeButtons) {
        BOOL sel = (b.tag == self.scope);
        b.backgroundColor = sel ? PM_CARD : [UIColor clearColor];
        [b setTitleColor:(sel ? PM_INK : PM_SUB) forState:UIControlStateNormal];
        b.layer.shadowColor = [UIColor blackColor].CGColor;
        b.layer.shadowOpacity = sel ? 0.10 : 0.0;
        b.layer.shadowRadius = 3;
        b.layer.shadowOffset = CGSizeMake(0, 1);
    }
}

- (void)scopeTapped:(UIButton *)sender {
    self.scope = sender.tag;
    [self styleScope];
}

#pragma mark 运营商行

- (UIView *)buildOperatorRow:(PMOperator *)op {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.backgroundColor = PM_CARD;
    row.layer.cornerRadius = 16;
    row.layer.borderWidth = 1;
    row.layer.borderColor = PM_LINE.CGColor;

    UILabel *logo = PMLabelText(op.shortName, 17, [UIColor whiteColor], UIFontWeightHeavy);
    logo.textAlignment = NSTextAlignmentCenter;
    logo.backgroundColor = op.color;
    logo.layer.cornerRadius = 12;
    logo.layer.masksToBounds = YES;
    logo.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [logo.widthAnchor constraintEqualToConstant:42],
        [logo.heightAnchor constraintEqualToConstant:42],
    ]];

    UILabel *nm = PMLabelText([NSString stringWithFormat:@"%@ · 原生5G", op.name], 14, PM_INK, UIFontWeightBold);
    UILabel *sub = PMLabelText([NSString stringWithFormat:@"PLMN %@ · %@", op.plmn, op.note], 10.5, PM_SUB, UIFontWeightRegular);
    sub.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];

    NSMutableArray *caps = [NSMutableArray array];
    for (NSInteger i = 0; i < op.caps.count; i++) {
        [caps addObject:PMCap(op.caps[i], i > 0)];
    }
    UIStackView *capRow = [[UIStackView alloc] initWithArrangedSubviews:caps];
    capRow.axis = UILayoutConstraintAxisHorizontal;
    capRow.spacing = 4;
    capRow.alignment = UIStackViewAlignmentCenter;
    capRow.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *info = PMVStack(@[ nm, sub, capRow ], 3);
    info.alignment = UIStackViewAlignmentLeading;

    UIButton *flash = PMButton(@"一键刷入", op.color, [UIColor whiteColor]);
    [flash addTarget:self action:@selector(flashTapped:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(flash, "pm_op", op, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UIStackView *rowStack = PMHStack(@[ logo, info, flash ], 11);
    rowStack.alignment = UIStackViewAlignmentCenter;
    PMPad(row, rowStack, UIEdgeInsetsMake(11, 12, 11, 12));

    // 长按进入强刷
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(opLongPress:)];
    [row addGestureRecognizer:lp];
    objc_setAssociatedObject(row, "pm_op", op, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    return row;
}

- (void)flashTapped:(UIButton *)sender {
    PMOperator *op = objc_getAssociatedObject(sender, "pm_op");
    if (!op) return;
    PMWizardViewController *w = [PMWizardViewController new];
    w.op = op;
    w.initialMode = 0;
    [self presentViewController:w animated:YES completion:nil];
}

- (void)opLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    PMOperator *op = objc_getAssociatedObject(g.view, "pm_op");
    if (!op) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:op.name
                                                              message:@"进入强刷模式（高级）？"
                                                       preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"强刷模式" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        PMForceViewController *f = [PMForceViewController new];
        f.op = op;
        [self presentViewController:f animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = g.view;
    ac.popoverPresentationController.sourceRect = g.view.bounds;
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark eSIM / 强刷入口

- (UIView *)buildESIMCard {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = PMHex(0xFAFAFC);
    v.layer.cornerRadius = 16;
    v.layer.borderWidth = 1.5;
    v.layer.borderColor = PMHex(0xC9C9CF).CGColor;

    UILabel *ic = PMLabelText(@"📡", 20, PM_SUB, UIFontWeightRegular);
    UILabel *t = PMLabelText(@"eSIM 原生 5G", 13, PMHex(0xA8A8AF), UIFontWeightBold);
    UILabel *s = PMLabelText(@"即将支持 · 海外 eSIM 双卡方案预留", 10, PMHex(0xA8A8AF), UIFontWeightRegular);
    UILabel *tag = PMLabelText(@"维护中", 10, PMHex(0xA8A8AF), UIFontWeightBold);

    UIStackView *col = PMVStack(@[ t, s ], 2);
    UIStackView *row = PMHStack(@[ ic, col, [UIView new], tag ], 10);
    PMPad(v, row, UIEdgeInsetsMake(12, 14, 12, 14));
    return v;
}

- (UIView *)buildForceEntry {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = PM_CARD;
    v.layer.cornerRadius = 16;
    v.layer.borderWidth = 1;
    v.layer.borderColor = PM_LINE.CGColor;
    v.userInteractionEnabled = YES;
    [v addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(forceEntryTapped)]];

    UILabel *t = PMLabelText(@"强刷模式 · 高级", 13, PMHex(0x8A5A00), UIFontWeightBold);
    UILabel *s = PMLabelText(@"绕过校验 · 空白卡可用 · 长按任一运营商亦可进入", 10, PM_SUB, UIFontWeightRegular);
    UILabel *arrow = PMLabelText(@"›", 20, PMHex(0xB8B8BE), UIFontWeightRegular);

    UIStackView *col = PMVStack(@[ t, s ], 2);
    UIStackView *row = PMHStack(@[ col, [UIView new], arrow ], 10);
    PMPad(v, row, UIEdgeInsetsMake(12, 16, 12, 16));
    return v;
}

- (void)forceEntryTapped {
    PMForceViewController *f = [PMForceViewController new];
    f.op = self.operators.firstObject;
    [self presentViewController:f animated:YES completion:nil];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDarkContent;
}

@end
