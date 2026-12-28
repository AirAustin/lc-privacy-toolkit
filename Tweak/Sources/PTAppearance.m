#import "PTAppearance.h"
#import "PTLocalization.h"
#import <QuartzCore/QuartzCore.h>

static UIColor *rgb(unsigned value) {
    return [UIColor colorWithRed:(value >> 16) / 255.0 green:((value >> 8) & 255) / 255.0
                            blue:(value & 255) / 255.0 alpha:1];
}

UIColor *PTCanvas(void) { return rgb(0x090D14); }
UIColor *PTInk(void)    { return rgb(0xF2F6FB); }
UIColor *PTMint(void)   { return rgb(0x63F1C5); }
static UIColor *muted(void) { return rgb(0xA9B6C8); }
static UIColor *surface(void) { return rgb(0x151C27); }

static UIColor *accent(NSInteger section) {
    static const unsigned colors[] = {
        0x63F1C5, 0x8BBFFF, 0xFFC582, 0xC6A7FF, 0x78DCF6, 0x90AEFF, 0x63F1C5, 0xC6A7FF
    };
    return rgb(colors[(NSUInteger)section % (sizeof(colors) / sizeof(colors[0]))]);
}

static UIFont *scaled(CGFloat size, UIFontWeight weight, UIFontTextStyle style) {
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:
        [UIFont systemFontOfSize:size weight:weight]];
}

void PTStyleNavigation(UINavigationController *navigation) {
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UINavigationBarAppearance *appearance = [UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = PTCanvas();
    appearance.shadowColor = rgb(0x202935);
    appearance.titleTextAttributes = @{
        NSForegroundColorAttributeName: PTInk(),
        NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightBold]
    };
    UINavigationBar *bar = navigation.navigationBar;
    bar.tintColor = PTMint();
    bar.standardAppearance = appearance;
    bar.compactAppearance = appearance;
    bar.scrollEdgeAppearance = appearance;
    bar.compactScrollEdgeAppearance = appearance;
}

void PTStyleTable(UITableView *table) {
    table.backgroundColor = PTCanvas();
    table.tintColor = PTMint();
    table.separatorColor = rgb(0x28313F);
    table.separatorInset = UIEdgeInsetsMake(0, 60, 0, 16);
    table.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    table.rowHeight = UITableViewAutomaticDimension;
    table.estimatedRowHeight = 68;
}

void PTStyleBadge(UIButton *button, BOOL enabled) {
    UIColor *tone = enabled ? PTMint() : muted();
    button.backgroundColor = [rgb(0x101924) colorWithAlphaComponent:0.96];
    button.layer.borderColor = [tone colorWithAlphaComponent:0.7].CGColor;
    [button setTitleColor:tone forState:UIControlStateNormal];
    button.tintColor = tone;
    button.accessibilityValue = enabled ? PTL(@"Enabled", @"Włączony") : PTL(@"Disabled", @"Wyłączony");
}

// SF Symbols are decoration only. A missing symbol on an older OS must not hide a setting.
static NSString *symbolForRow(PTListStyle style, NSIndexPath *index) {
    switch (style) {
        case PTListDevice: return @"iphone";
        case PTListSystem: return @"square.stack.3d.up";
        case PTListSIM: return @"simcard";
        case PTListFlags: return @"slider.horizontal.3";
        case PTListMain: break;
    }
    static NSArray<NSArray<NSString *> *> *symbols;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        symbols = @[
            @[@"sparkles", @"power", @"capsule", @"iphone.radiowaves.left.and.right", @"hand.tap", @"globe"],
            @[@"iphone", @"cube", @"square.stack.3d.up", @"number", @"tag", @"internaldrive", @"chart.pie", @"memorychip", @"cpu"],
            @[@"waveform.path.ecg", @"timer", @"stopwatch", @"calendar.badge.clock", @"folder", @"thermometer", @"battery.75", @"bolt"],
            @[@"rectangle.expand.vertical", @"aspectratio", @"speedometer", @"figure.wave", @"moon", @"sun.max"],
            @[@"text.bubble", @"globe.europe.africa", @"map", @"clock", @"clock.arrow.circlepath", @"calendar", @"ruler", @"keyboard", @"character"],
            @[@"person.crop.circle", @"scope", @"flame", @"simcard", @"network", @"point.3.connected.trianglepath.dotted", @"wifi.slash", @"eye.slash", @"shield"],
            @[@"square.stack", @"key", @"globe", @"chevron.left.forwardslash.chevron.right", @"safari", @"circle.grid.3x3", @"externaldrive", @"folder", @"shippingbox", @"doc.on.clipboard", @"trash", @"arrow.triangle.2.circlepath", @"trash"],
            @[@"square.and.arrow.up", @"square.and.arrow.down", @"doc.on.doc", @"doc.on.clipboard", @"curlybraces"]
        ];
    });
    if (index.section < (NSInteger)symbols.count && index.row < (NSInteger)symbols[index.section].count)
        return symbols[index.section][index.row];
    return @"slider.horizontal.3";
}

static UIImage *tile(NSString *symbol, UIColor *color) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:15
        weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [UIImage systemImageNamed:symbol withConfiguration:config]
        ?: [UIImage systemImageNamed:@"circle.fill" withConfiguration:config];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[color colorWithAlphaComponent:0.115] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 32, 32) cornerRadius:10] fill];
        [[glyph imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal]
            drawAtPoint:CGPointMake(16 - glyph.size.width/2, 16 - glyph.size.height/2)];
    }];
}

void PTStyleRow(UITableViewCell *cell, NSString *title, NSString *detail,
                PTListStyle style, NSIndexPath *index, BOOL action) {
    BOOL destructive = action && ([title hasPrefix:@"Wyczyść "] || [title hasPrefix:@"Zrotuj i wyczyść "] ||
                                  [title hasPrefix:@"Clear "] || [title hasPrefix:@"Rotate & Clear "]);
    UIColor *color = destructive ? rgb(0xFF8894) :
        (style == PTListMain ? accent(index.section) : (style == PTListDevice ? accent(1) : PTMint()));
    cell.backgroundColor = surface();
    cell.tintColor = PTMint();
    cell.selectedBackgroundView = [UIView new];
    cell.selectedBackgroundView.backgroundColor = rgb(0x263346);
    if ([cell.accessoryView isKindOfClass:UISwitch.class]) {
        ((UISwitch *)cell.accessoryView).onTintColor = rgb(0x20BD91);
    }
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 14, 12, 12);
    content.image = tile(symbolForRow(style, index), color);
    content.imageToTextPadding = 12;
    content.textToSecondaryTextVerticalPadding = 4;
    content.text = title;
    content.textProperties.font = scaled(15, UIFontWeightSemibold, UIFontTextStyleBody);
    content.textProperties.color = action ? color : PTInk();
    content.textProperties.numberOfLines = 0;
    content.secondaryText = detail;
    content.secondaryTextProperties.font = scaled(13, UIFontWeightRegular, UIFontTextStyleFootnote);
    content.secondaryTextProperties.color = muted();
    content.secondaryTextProperties.numberOfLines = 0;
    content.secondaryTextProperties.lineBreakMode = NSLineBreakByWordWrapping;
    cell.contentConfiguration = content;
}

static UILabel *label(NSString *text, UIFont *font, UIColor *color) {
    UILabel *view = [UILabel new];
    view.text = text;
    view.font = font;
    view.textColor = color;
    view.numberOfLines = 0;
    view.adjustsFontForContentSizeCategory = YES;
    return view;
}

static void pin(UIView *view, UIView *parent, CGFloat top, CGFloat side, CGFloat bottom) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [parent addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:side],
        [view.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor constant:-side],
        [view.topAnchor constraintEqualToAnchor:parent.topAnchor constant:top],
        [view.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-bottom]
    ]];
}

UIView *PTSectionHeading(NSString *title, NSInteger section) {
    UITableViewHeaderFooterView *header = [[UITableViewHeaderFooterView alloc] initWithReuseIdentifier:nil];
    header.backgroundView = [UIView new];
    header.backgroundView.backgroundColor = PTCanvas();
    UILabel *number = label([NSString stringWithFormat:@"%02ld", (long)section],
        [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightBold], accent(section));
    number.isAccessibilityElement = NO;
    [number setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [number setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *heading = label(title, scaled(17, UIFontWeightBold, UIFontTextStyleHeadline), PTInk());
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[number, heading]];
    line.alignment = UIStackViewAlignmentFirstBaseline;
    line.spacing = 10;
    [header.contentView addSubview:line];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *margins = header.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [line.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [line.topAnchor constraintEqualToAnchor:header.contentView.topAnchor constant:section ? 24 : 16],
        [line.bottomAnchor constraintEqualToAnchor:header.contentView.bottomAnchor constant:-10]
    ]];
    return header;
}

// The gradient and print belong to the cell, so their geometry follows the actual sheet width.
@interface PTProfileBackdrop : UIView
@end

@implementation PTProfileBackdrop
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat width = CGRectGetWidth(self.bounds);
    if (!ctx || width <= 0) return;
    CGFloat locations[] = {0, 0.58, 1};
    NSArray *stops = @[(id)rgb(0x152338).CGColor, (id)rgb(0x103F42).CGColor, (id)surface().CGColor];
    CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)stops, locations);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(width * 0.3, 130), CGPointMake(width, 0),
        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGFloat size = MIN(138, width * 0.35);
    CGContextSaveGState(ctx);
    if (width < 340 || UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory))
        CGContextSetAlpha(ctx, 0.35);
    CGContextTranslateCTM(ctx, width - size * 0.51, 79);
    CGContextScaleCTM(ctx, size / 128, size / 128);
    CGContextRotateCTM(ctx, 0.38);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineWidth(ctx, 2.4);
    for (int i = 0; i < 10; ++i) {
        CGFloat r = 5.5 + i * 5.8;
        CGFloat opacity = 0.67 - i * 0.052;
        CGContextSetStrokeColorWithColor(ctx, [PTMint() colorWithAlphaComponent:opacity].CGColor);
        CGContextMoveToPoint(ctx, -r - (9-i)*2, 43 - i*3);
        CGContextAddCurveToPoint(ctx, -r, 27, -r, 11, -r, -6);
        CGContextAddCurveToPoint(ctx, -r, -6-r*1.35, r, -6-r*1.35, r, -6);
        CGContextAddCurveToPoint(ctx, r, 12, r*0.98, 36, r - 14, 58 - i*i*0.53);
        CGFloat dash[] = {41 + 5*i, 7, 76 + 4*i, 6, 90};
        CGContextSetLineDash(ctx, i*13, dash, 5);
        CGContextStrokePath(ctx);
    }
    CGContextRestoreGState(ctx);
}
@end

UITableViewCell *PTProfileCard(NSString *action, NSString *summary, NSString *model,
                               NSString *system, NSString *display, NSString *extras) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = surface();
    cell.backgroundView = [PTProfileBackdrop new];
    cell.selectedBackgroundView = [UIView new];
    cell.selectedBackgroundView.backgroundColor = [PTMint() colorWithAlphaComponent:0.14];
    cell.isAccessibilityElement = YES;
    cell.accessibilityLabel = action;
    cell.accessibilityValue = summary;
    cell.accessibilityTraits = UIAccessibilityTraitButton;

    UILabel *caption = label(PTL(@"DEVICE PROFILE", @"PROFIL URZĄDZENIA"), [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightBold], PTMint());
    UILabel *device = label(model, scaled(25, UIFontWeightBold, UIFontTextStyleTitle2), PTInk());
    UILabel *spec = label(system, scaled(14, UIFontWeightMedium, UIFontTextStyleSubheadline), PTInk());
    UILabel *pixels = label(display, scaled(13, UIFontWeightRegular, UIFontTextStyleFootnote), rgb(0xBDCDDB));
    UILabel *locale = label(extras, pixels.font, pixels.textColor);
    // Keep a single native row and a single tap target, including the highlighted caption.
    UIView *stripe = [UIView new];
    stripe.backgroundColor = PTMint();
    stripe.layer.cornerRadius = 13;
    stripe.layer.cornerCurve = kCACornerCurveContinuous;
    UILabel *cta = label(action, scaled(15, UIFontWeightBold, UIFontTextStyleBody), PTCanvas());
    cta.textAlignment = NSTextAlignmentCenter;
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[
        [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sparkles"]], cta,
        [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.right"]]
    ]];
    line.tintColor = PTCanvas();
    line.alignment = UIStackViewAlignmentCenter;
    line.spacing = 7;
    [cta setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [cta setContentHuggingPriority:249 forAxis:UILayoutConstraintAxisHorizontal];
    pin(line, stripe, 13, 14, 13);

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[caption, device, spec, pixels, locale, stripe]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.userInteractionEnabled = NO;
    stack.spacing = 4;
    [stack setCustomSpacing:8 afterView:caption];
    [stack setCustomSpacing:7 afterView:device];
    [stack setCustomSpacing:18 afterView:locale];
    pin(stack, cell.contentView, 19, 17, 16);
    return cell;
}
