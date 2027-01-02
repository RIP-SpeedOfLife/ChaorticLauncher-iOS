#import "ChaorticUI.h"

UIColor *chColor(unsigned rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

NSString *CT(NSString *pt, NSString *en, NSString *es) {
    NSString *l = NSLocale.preferredLanguages.firstObject ?: @"en";
    return [l hasPrefix:@"pt"] ? pt : [l hasPrefix:@"es"] ? es : en;
}

void ChaorticApplyTheme(UIWindow *window) {
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    window.tintColor = CH_GOLD;
    window.backgroundColor = CH_BG;

    UINavigationBarAppearance *bar = [UINavigationBarAppearance new];
    [bar configureWithOpaqueBackground];
    bar.backgroundColor = CH_BG;
    bar.shadowColor = UIColor.clearColor;
    bar.titleTextAttributes = @{NSForegroundColorAttributeName: CH_CREAM};
    UINavigationBar *nav = [UINavigationBar appearance];
    nav.standardAppearance = bar;
    nav.scrollEdgeAppearance = bar;
    nav.compactAppearance = bar;
    nav.tintColor = CH_GOLD;

    [UITableView appearance].backgroundColor = CH_BG;
    [UITableViewCell appearance].backgroundColor = CH_CARD;
    [UISwitch appearance].onTintColor = CH_ACCENT;
    [UISegmentedControl appearance].selectedSegmentTintColor = CH_ACCENT;
    [UISegmentedControl appearance].backgroundColor = CH_CARD;
    [[UISegmentedControl appearance] setTitleTextAttributes:@{NSForegroundColorAttributeName: CH_CREAM} forState:UIControlStateNormal];
    [[UILabel appearanceWhenContainedInInstancesOfClasses:@[UITableViewHeaderFooterView.class]] setTextColor:CH_GOLD];
}

UILabel *chLabel(NSString *text, CGFloat size, UIColor *color, BOOL bold) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.textColor = color;
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.numberOfLines = 0;
    return l;
}

UIButton *chButton(NSString *title, UIColor *color, UIColor *text, void (^tap)(UIButton *b)) {
    // O botao do sistema apaga o texto ao toque, e em um iPad com iPadOS 27 o de Jogar ficou vazio atras de um aviso
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:text forState:UIControlStateNormal];
    [b setTitleColor:[text colorWithAlphaComponent:0.6] forState:UIControlStateHighlighted];
    b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.6;
    b.backgroundColor = color;
    b.layer.cornerRadius = 12;
    b.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 10);
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    if (tap) {
        __weak UIButton *weak = b;
        [b addAction:[UIAction actionWithHandler:^(UIAction *a) {
            UIButton *strong = weak;
            if (strong) tap(strong);
        }] forControlEvents:UIControlEventPrimaryActionTriggered];
    }
    return b;
}

#pragma mark - Abas

@implementation ChaorticTabs {
    UIStackView *_row;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.backgroundColor = CH_BG;
    _row = [UIStackView new];
    _row.distribution = UIStackViewDistributionFillEqually;
    _row.spacing = 4;
    NSArray<NSString *> *names = @[CT(@"Jogar", @"Play", @"Jugar"), CT(@"Versões", @"Versions", @"Versiones"),
        CT(@"Loja", @"Store", @"Tienda"), CT(@"Otimizar", @"Optimize", @"Optimizar"), CT(@"Ajustes", @"Settings", @"Ajustes")];
    __weak ChaorticTabs *weakSelf = self;
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        UIButton *b = chButton(names[i], CH_CARD, CH_CREAM, ^(UIButton *x) {
            ChaorticTabs *me = weakSelf;
            me.selected = i;
            if (me.pick) me.pick(i);
        });
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 3, 0, 3);
        [_row addArrangedSubview:b];
    }
    [self addSubview:_row];
    self.selected = 0;
    return self;
}

- (void)setSelected:(NSInteger)selected {
    _selected = selected;
    for (NSInteger i = 0; i < (NSInteger)_row.arrangedSubviews.count; i++) {
        UIButton *b = (UIButton *)_row.arrangedSubviews[i];
        b.backgroundColor = i == selected ? CH_ACCENT : CH_CARD;
        [b setTitleColor:i == selected ? UIColor.whiteColor : CH_CREAM forState:UIControlStateNormal];
        b.accessibilityTraits = i == selected ? UIAccessibilityTraitButton | UIAccessibilityTraitSelected : UIAccessibilityTraitButton;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat left = MAX(10, self.safeAreaInsets.left), right = MAX(10, self.safeAreaInsets.right);
    _row.frame = CGRectMake(left, 8, MAX(0, self.bounds.size.width - left - right), 48);
}
@end

#pragma mark - Página

@implementation ChaorticPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CH_BG;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];
    self.body = [UIStackView new];
    self.body.axis = UILayoutConstraintAxisVertical;
    self.body.spacing = 12;
    self.body.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:self.body];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.contentLayoutGuide.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [self.body.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [self.body.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [self.body.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.body.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // as abas não têm barra em cima; as telas abertas por elas têm (com o botão de voltar)
    [self.navigationController setNavigationBarHidden:self.navigationController.viewControllers.firstObject == self animated:animated];
    [self refresh];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController.viewControllers.count > 1) [self.navigationController setNavigationBarHidden:NO animated:animated];
}

- (void)refresh {
}

- (void)clear:(UIStackView *)box {
    for (UIView *v in box.arrangedSubviews.copy) [v removeFromSuperview];
}

- (void)title:(NSString *)text in:(UIStackView *)box {
    UILabel *l = chLabel(text, 20, CH_GOLD, YES);
    l.accessibilityTraits = UIAccessibilityTraitHeader;
    [box addArrangedSubview:l];
}

- (UIStackView *)cardIn:(UIStackView *)box {
    UIView *back = [UIView new];
    back.backgroundColor = CH_CARD;
    back.layer.cornerRadius = 12;
    UIStackView *k = [UIStackView new];
    k.axis = UILayoutConstraintAxisVertical;
    k.spacing = 8;
    k.translatesAutoresizingMaskIntoConstraints = NO;
    [back addSubview:k];
    [NSLayoutConstraint activateConstraints:@[
        [k.topAnchor constraintEqualToAnchor:back.topAnchor constant:14],
        [k.bottomAnchor constraintEqualToAnchor:back.bottomAnchor constant:-14],
        [k.leadingAnchor constraintEqualToAnchor:back.leadingAnchor constant:16],
        [k.trailingAnchor constraintEqualToAnchor:back.trailingAnchor constant:-16],
    ]];
    [box addArrangedSubview:back];
    return k;
}
@end
