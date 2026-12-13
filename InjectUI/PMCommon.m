#import "PMCommon.h"

UIColor *PMHex(NSUInteger rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

UILabel *PMLabelText(NSString *text, CGFloat size, UIColor *color, UIFontWeight weight) {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = [UIFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    l.numberOfLines = 0;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    return l;
}

UIView *PMCardView(void) {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = PM_CARD;
    v.layer.cornerRadius = 18;
    v.layer.borderWidth = 1;
    v.layer.borderColor = [[UIColor blackColor] colorWithAlphaComponent:0.04].CGColor;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

UIView *PMFill(UIView *inner, UIEdgeInsets insets) {
    UIView *box = [[UIView alloc] init];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:box.topAnchor constant:insets.top],
        [inner.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:insets.left],
        [inner.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-insets.right],
        [inner.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-insets.bottom],
    ]];
    return box;
}

UIView *PMCardHeader(NSString *title, NSString *badge, UIColor *badgeColor, UIColor *badgeBg) {
    UILabel *t = PMLabelText(title, 13, PM_SUB, UIFontWeightBold);

    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:t];

    NSMutableArray *cs = [NSMutableArray array];
    [cs addObject:[t.leadingAnchor constraintEqualToAnchor:row.leadingAnchor]];
    [cs addObject:[t.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]];
    [cs addObject:[row.heightAnchor constraintGreaterThanOrEqualToConstant:24]];

    if (badge.length > 0) {
        UILabel *b = PMPill(badge, badgeColor, badgeBg);
        [row addSubview:b];
        [cs addObject:[b.trailingAnchor constraintEqualToAnchor:row.trailingAnchor]];
        [cs addObject:[b.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]];
        [cs addObject:[b.leadingAnchor constraintGreaterThanOrEqualToAnchor:t.trailingAnchor constant:8]];
    }
    [NSLayoutConstraint activateConstraints:cs];
    return row;
}

UILabel *PMPill(NSString *text, UIColor *fg, UIColor *bg) {
    UILabel *l = PMLabelText(text, 11, fg, UIFontWeightBold);
    l.textAlignment = NSTextAlignmentCenter;
    l.backgroundColor = bg;
    l.layer.cornerRadius = 11;
    l.layer.masksToBounds = YES;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    // 通过内边距实现胶囊外观
    CGFloat w = [text sizeWithAttributes:@{NSFontAttributeName : l.font}].width + 18;
    [NSLayoutConstraint activateConstraints:@[
        [l.heightAnchor constraintEqualToConstant:22],
        [l.widthAnchor constraintGreaterThanOrEqualToConstant:w],
    ]];
    return l;
}

UIButton *PMButton(NSString *title, UIColor *bg, UIColor *fg) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:fg forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightBold];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 11;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [b.heightAnchor constraintEqualToConstant:34],
        [b.widthAnchor constraintGreaterThanOrEqualToConstant:74],
    ]];
    b.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
    return b;
}

UIView *PMHairline(void) {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = PM_LINE;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [v.heightAnchor constraintEqualToConstant:1].active = YES;
    return v;
}

UIStackView *PMVStack(NSArray *views, CGFloat spacing) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = spacing;
    s.alignment = UIStackViewAlignmentFill;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    return s;
}

UIStackView *PMHStack(NSArray *views, CGFloat spacing) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = UILayoutConstraintAxisHorizontal;
    s.spacing = spacing;
    s.alignment = UIStackViewAlignmentCenter;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    return s;
}

void PMPad(UIView *card, UIView *content, UIEdgeInsets insets) {
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:insets.top],
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:insets.left],
        [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-insets.right],
        [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-insets.bottom],
    ]];
}
