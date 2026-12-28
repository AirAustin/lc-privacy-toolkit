#import "PDAppearance.h"
#import "PDLocalization.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

static UIColor *pd_rgb(unsigned value) {
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0
                           green:((value >> 8) & 0xFF) / 255.0
                            blue:(value & 0xFF) / 255.0
                           alpha:1.0];
}

UIColor *PDCanvas(void)          { return pd_rgb(0x090D14); }
UIColor *PDSurface(void)         { return pd_rgb(0x151C27); }
UIColor *PDSurfaceElevated(void) { return pd_rgb(0x1C2636); }
UIColor *PDBorderColor(void)     { return pd_rgb(0x28313F); }
UIColor *PDInk(void)             { return pd_rgb(0xF2F6FB); }
UIColor *PDMuted(void)           { return pd_rgb(0xA9B6C8); }
UIColor *PDMint(void)            { return pd_rgb(0x63F1C5); }
UIColor *PDAmber(void)           { return pd_rgb(0xFFC582); }
UIColor *PDCoral(void)           { return pd_rgb(0xFF7A8A); }
UIColor *PDSky(void)             { return pd_rgb(0x8BBFFF); }

UIColor *PDAccentForSection(NSInteger section) {
    static const unsigned palette[] = {
        0x63F1C5, 0x8BBFFF, 0xFFC582, 0xC6A7FF, 0x78DCF6, 0x90AEFF, 0x63F1C5, 0xFF9EB3
    };
    NSUInteger count = sizeof(palette) / sizeof(palette[0]);
    return pd_rgb(palette[(NSUInteger)(section < 0 ? 0 : section) % count]);
}

UIColor *PDColorForTone(PDBadgeTone tone) {
    switch (tone) {
        case PDBadgeToneMint:  return PDMint();
        case PDBadgeToneAmber: return PDAmber();
        case PDBadgeToneCoral: return PDCoral();
        case PDBadgeToneSky:   return PDSky();
        case PDBadgeToneMuted: return PDMuted();
    }
    return PDMuted();
}

static UIFont *pd_scaled(CGFloat size, UIFontWeight weight, UIFontTextStyle style) {
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:
        [UIFont systemFontOfSize:size weight:weight]];
}

static UILabel *pd_label(NSString *text, UIFont *font, UIColor *color) {
    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = text;
    lbl.font = font;
    lbl.textColor = color;
    lbl.numberOfLines = 0;
    lbl.adjustsFontForContentSizeCategory = YES;
    return lbl;
}

void PDStyleNavigation(UINavigationController *navigation) {
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = PDCanvas();
    appearance.shadowColor = pd_rgb(0x202935);
    appearance.titleTextAttributes = @{
        NSForegroundColorAttributeName: PDInk(),
        NSFontAttributeName: [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold]
    };
    appearance.largeTitleTextAttributes = @{
        NSForegroundColorAttributeName: PDInk(),
        NSFontAttributeName: [UIFont systemFontOfSize:28.0 weight:UIFontWeightBold]
    };
    UINavigationBar *bar = navigation.navigationBar;
    bar.tintColor = PDMint();
    bar.standardAppearance = appearance;
    bar.compactAppearance = appearance;
    bar.scrollEdgeAppearance = appearance;
    if (@available(iOS 15.0, *)) {
        bar.compactScrollEdgeAppearance = appearance;
    }
}

void PDStyleTable(UITableView *table) {
    table.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    table.backgroundColor = PDCanvas();
    table.tintColor = PDMint();
    table.separatorColor = PDBorderColor();
    table.separatorInset = UIEdgeInsetsMake(0, 60, 0, 16);
    table.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    table.rowHeight = UITableViewAutomaticDimension;
    table.estimatedRowHeight = 74.0;
    if (@available(iOS 15.0, *)) {
        table.sectionHeaderTopPadding = 4.0;
    }
}

void PDStyleSegmentedControl(UISegmentedControl *segmented) {
    segmented.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    segmented.backgroundColor = PDSurface();
    segmented.selectedSegmentTintColor = pd_rgb(0x16383B);
    [segmented setTitleTextAttributes:@{
        NSForegroundColorAttributeName: PDMuted(),
        NSFontAttributeName: [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold]
    } forState:UIControlStateNormal];
    [segmented setTitleTextAttributes:@{
        NSForegroundColorAttributeName: PDMint(),
        NSFontAttributeName: [UIFont systemFontOfSize:12.5 weight:UIFontWeightBold]
    } forState:UIControlStateSelected];
}

void PDStyleSearchController(UISearchController *searchController) {
    UISearchBar *bar = searchController.searchBar;
    bar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    bar.tintColor = PDMint();
    bar.barStyle = UIBarStyleBlack;
    UITextField *tf = bar.searchTextField;
    tf.backgroundColor = PDSurface();
    tf.textColor = PDInk();
    tf.tintColor = PDMint();
}

UIImage *PDIconTile(NSString *symbolName, UIColor *tintColor) {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15.0
                                                                                      weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [UIImage systemImageNamed:symbolName withConfiguration:cfg]
                  ?: [UIImage systemImageNamed:@"circle.fill" withConfiguration:cfg];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32.0, 32.0)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        [[tintColor colorWithAlphaComponent:0.13] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 32, 32) cornerRadius:10.0] fill];
        [[tintColor colorWithAlphaComponent:0.24] setStroke];
        UIBezierPath *border = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0.5, 0.5, 31, 31) cornerRadius:9.5];
        border.lineWidth = 1.0;
        [border stroke];
        if (glyph) {
            UIImage *tinted = [glyph imageWithTintColor:tintColor renderingMode:UIImageRenderingModeAlwaysOriginal];
            [tinted drawAtPoint:CGPointMake(16.0 - tinted.size.width / 2.0, 16.0 - tinted.size.height / 2.0)];
        }
    }];
}

static UIView *pd_make_pill_badge(NSString *text, PDBadgeTone tone) {
    UIColor *color = PDColorForTone(tone);
    UIView *pill = [[UIView alloc] init];
    pill.backgroundColor = [color colorWithAlphaComponent:0.14];
    pill.layer.cornerRadius = 8.0;
    pill.layer.cornerCurve = kCACornerCurveContinuous;
    pill.layer.borderWidth = 1.0;
    pill.layer.borderColor = [color colorWithAlphaComponent:0.38].CGColor;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = text;
    lbl.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightBold];
    lbl.textColor = color;
    [lbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [lbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [pill addSubview:lbl];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:7.5],
        [lbl.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-7.5],
        [lbl.topAnchor constraintEqualToAnchor:pill.topAnchor constant:3.5],
        [lbl.bottomAnchor constraintEqualToAnchor:pill.bottomAnchor constant:-3.5]
    ]];
    return pill;
}

UIView *PDSectionHeader(NSString *title, NSString * _Nullable rightBadge, NSInteger sectionIndex) {
    UITableViewHeaderFooterView *header = [[UITableViewHeaderFooterView alloc] initWithReuseIdentifier:nil];
    header.backgroundView = [[UIView alloc] init];
    header.backgroundView.backgroundColor = PDCanvas();

    UIColor *accent = PDAccentForSection(sectionIndex);
    UILabel *numLbl = pd_label([NSString stringWithFormat:@"%02ld", (long)(sectionIndex + 1)],
                               [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightBold],
                               accent);
    [numLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [numLbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UILabel *titleLbl = pd_label(title, pd_scaled(16.0, UIFontWeightBold, UIFontTextStyleHeadline), PDInk());

    NSMutableArray<UIView *> *items = [NSMutableArray arrayWithObjects:numLbl, titleLbl, nil];
    if (rightBadge.length > 0) {
        UIView *pill = pd_make_pill_badge(rightBadge, PDBadgeToneSky);
        [items addObject:pill];
    }

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:items];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 9.0;
    [header.contentView addSubview:stack];

    UILayoutGuide *margins = header.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:header.contentView.topAnchor constant:(sectionIndex > 0 ? 18.0 : 10.0)],
        [stack.bottomAnchor constraintEqualToAnchor:header.contentView.bottomAnchor constant:-8.0]
    ]];
    return header;
}

void PDStyleRowCell(UITableViewCell *cell,
                    NSString *title,
                    NSString * _Nullable subtitle,
                    NSString *symbolName,
                    UIColor *accentColor,
                    NSString * _Nullable badgeText,
                    PDBadgeTone badgeTone,
                    BOOL isAction,
                    BOOL monospacedDetail) {
    cell.backgroundColor = PDSurface();
    cell.tintColor = PDMint();
    UIView *sel = [[UIView alloc] init];
    sel.backgroundColor = pd_rgb(0x233144);
    cell.selectedBackgroundView = sel;

    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12.0, 14.0, 12.0, 12.0);
    content.image = PDIconTile(symbolName, accentColor);
    content.imageToTextPadding = 12.0;
    content.textToSecondaryTextVerticalPadding = 4.5;
    content.text = title;
    content.textProperties.font = pd_scaled(14.5, UIFontWeightSemibold, UIFontTextStyleBody);
    content.textProperties.color = isAction ? accentColor : PDInk();
    content.textProperties.numberOfLines = 0;

    if (subtitle.length > 0) {
        content.secondaryText = subtitle;
        content.secondaryTextProperties.font = monospacedDetail
            ? [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightRegular]
            : pd_scaled(12.5, UIFontWeightRegular, UIFontTextStyleFootnote);
        content.secondaryTextProperties.color = monospacedDetail ? pd_rgb(0xD3DFEE) : PDMuted();
        content.secondaryTextProperties.numberOfLines = 0;
        content.secondaryTextProperties.lineBreakMode = NSLineBreakByWordWrapping;
    }

    cell.contentConfiguration = content;
    if (badgeText.length > 0) {
        cell.accessoryView = pd_make_pill_badge(badgeText, badgeTone);
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else if (isAction) {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.accessoryView = nil;
    }
}

// Tło karty głównej z gradientem miętowo-granatowym oraz geometrycznymi łukami radaru
@interface PDHeroBackdropView : UIView
@end

@implementation PDHeroBackdropView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (!ctx || w <= 0 || h <= 0) return;

    CGFloat locs[] = {0.0, 0.55, 1.0};
    NSArray *colors = @[
        (id)pd_rgb(0x152338).CGColor,
        (id)pd_rgb(0x103F42).CGColor,
        (id)PDSurface().CGColor
    ];
    CGGradientRef grad = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, locs);
    CGContextDrawLinearGradient(ctx, grad,
                                CGPointMake(w * 0.22, h),
                                CGPointMake(w, 0),
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(grad);

    // Dekoracyjne koncentryczne łuki skanera w prawym górnym narożniku (stylistyka PT)
    CGContextSaveGState(ctx);
    CGFloat centerX = w - 34.0;
    CGFloat centerY = 46.0;
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineWidth(ctx, 2.0);
    for (int i = 0; i < 7; i++) {
        CGFloat radius = 16.0 + i * 11.5;
        CGFloat alpha = 0.34 - (i * 0.04);
        if (alpha <= 0) continue;
        CGContextSetStrokeColorWithColor(ctx, [PDMint() colorWithAlphaComponent:alpha].CGColor);
        CGFloat dash[] = {24.0 + i * 6.0, 8.0, 14.0, 8.0};
        CGContextSetLineDash(ctx, i * 7.0, dash, 4);
        CGContextAddArc(ctx, centerX, centerY, radius, 0.35 * M_PI, 1.38 * M_PI, 0);
        CGContextStrokePath(ctx);
    }
    CGContextRestoreGState(ctx);
}
@end

static UIView *pd_counter_box(NSString *title, NSUInteger value, UIColor *tone) {
    UIView *box = [[UIView alloc] init];
    box.backgroundColor = [PDCanvas() colorWithAlphaComponent:0.46];
    box.layer.cornerRadius = 11.0;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    box.layer.borderWidth = 1.0;
    box.layer.borderColor = [tone colorWithAlphaComponent:0.35].CGColor;

    UILabel *valLbl = pd_label([NSString stringWithFormat:@"%lu", (unsigned long)value],
                               [UIFont monospacedSystemFontOfSize:18.0 weight:UIFontWeightBold],
                               tone);
    valLbl.textAlignment = NSTextAlignmentCenter;

    UILabel *capLbl = pd_label(title,
                               [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold],
                               PDMuted());
    capLbl.textAlignment = NSTextAlignmentCenter;

    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[valLbl, capLbl]];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = 2.0;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:st];

    [NSLayoutConstraint activateConstraints:@[
        [st.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:8.0],
        [st.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-8.0],
        [st.topAnchor constraintEqualToAnchor:box.topAnchor constant:8.0],
        [st.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-8.0]
    ]];
    return box;
}

UITableViewCell *PDHeroSummaryCell(NSString *caption,
                                   NSString *headline,
                                   NSString *deviceLine,
                                   NSString *screenAndContainerLine,
                                   NSUInteger okCount,
                                   NSUInteger warnCount,
                                   NSUInteger errCount,
                                   NSString * _Nullable actionTitle) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = PDSurface();
    cell.backgroundView = [[PDHeroBackdropView alloc] init];
    UIView *sel = [[UIView alloc] init];
    sel.backgroundColor = [PDMint() colorWithAlphaComponent:0.12];
    cell.selectedBackgroundView = sel;
    cell.selectionStyle = actionTitle.length > 0 ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;

    UIColor *headlineColor = errCount > 0 ? PDCoral() : (warnCount > 0 ? PDAmber() : PDMint());
    UILabel *capLbl = pd_label(caption, [UIFont monospacedSystemFontOfSize:11.0 weight:UIFontWeightBold], PDMint());
    UILabel *headLbl = pd_label(headline, pd_scaled(22.0, UIFontWeightBold, UIFontTextStyleTitle2), headlineColor);
    UILabel *devLbl = pd_label(deviceLine, pd_scaled(14.0, UIFontWeightSemibold, UIFontTextStyleSubheadline), PDInk());
    UILabel *subLbl = pd_label(screenAndContainerLine, pd_scaled(12.5, UIFontWeightRegular, UIFontTextStyleFootnote), pd_rgb(0xBDCDDB));

    UIStackView *counters = [[UIStackView alloc] initWithArrangedSubviews:@[
        pd_counter_box(PDL(@"CONSISTENT", @"SPÓJNE"), okCount, PDMint()),
        pd_counter_box(PDL(@"WARNINGS", @"UWAGI"), warnCount, PDAmber()),
        pd_counter_box(PDL(@"ERRORS", @"BŁĘDY"), errCount, PDCoral())
    ]];
    counters.axis = UILayoutConstraintAxisHorizontal;
    counters.distribution = UIStackViewDistributionFillEqually;
    counters.spacing = 8.0;

    NSMutableArray<UIView *> *rows = [NSMutableArray arrayWithObjects:capLbl, headLbl, devLbl, subLbl, counters, nil];

    if (actionTitle.length > 0) {
        UIView *ctaBar = [[UIView alloc] init];
        ctaBar.backgroundColor = PDMint();
        ctaBar.layer.cornerRadius = 12.0;
        ctaBar.layer.cornerCurve = kCACornerCurveContinuous;

        UILabel *ctaLbl = pd_label(actionTitle, pd_scaled(14.5, UIFontWeightBold, UIFontTextStyleBody), PDCanvas());
        ctaLbl.textAlignment = NSTextAlignmentCenter;
        UIImageView *iconLeft = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"]];
        UIImageView *iconRight = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.right"]];
        UIStackView *ctaLine = [[UIStackView alloc] initWithArrangedSubviews:@[iconLeft, ctaLbl, iconRight]];
        ctaLine.tintColor = PDCanvas();
        ctaLine.alignment = UIStackViewAlignmentCenter;
        ctaLine.spacing = 7.0;
        ctaLine.translatesAutoresizingMaskIntoConstraints = NO;
        [ctaLbl setContentHuggingPriority:249 forAxis:UILayoutConstraintAxisHorizontal];
        [ctaBar addSubview:ctaLine];

        [NSLayoutConstraint activateConstraints:@[
            [ctaLine.leadingAnchor constraintEqualToAnchor:ctaBar.leadingAnchor constant:14.0],
            [ctaLine.trailingAnchor constraintEqualToAnchor:ctaBar.trailingAnchor constant:-14.0],
            [ctaLine.topAnchor constraintEqualToAnchor:ctaBar.topAnchor constant:11.5],
            [ctaLine.bottomAnchor constraintEqualToAnchor:ctaBar.bottomAnchor constant:-11.5]
        ]];
        [rows addObject:ctaBar];
    }

    UIStackView *mainStack = [[UIStackView alloc] initWithArrangedSubviews:rows];
    mainStack.axis = UILayoutConstraintAxisVertical;
    mainStack.spacing = 5.0;
    mainStack.userInteractionEnabled = NO;
    [mainStack setCustomSpacing:6.0 afterView:capLbl];
    [mainStack setCustomSpacing:6.0 afterView:headLbl];
    [mainStack setCustomSpacing:12.0 afterView:subLbl];
    [mainStack setCustomSpacing:14.0 afterView:counters];
    mainStack.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:mainStack];

    [NSLayoutConstraint activateConstraints:@[
        [mainStack.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16.0],
        [mainStack.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16.0],
        [mainStack.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:18.0],
        [mainStack.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-16.0]
    ]];
    return cell;
}
