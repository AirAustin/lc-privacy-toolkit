#import <UIKit/UIKit.h>

// Styling is confined to the toolkit's own views. Never use global UIAppearance proxies.
UIColor *PTInk(void);
UIColor *PTMint(void);
UIColor *PTCanvas(void);
void PTStyleNavigation(UINavigationController *navigation);
void PTStyleTable(UITableView *table);
void PTStyleBadge(UIButton *button, BOOL enabled);

typedef NS_ENUM(NSInteger, PTListStyle) {
    PTListMain, PTListDevice, PTListSystem, PTListSIM, PTListFlags
};

void PTStyleRow(UITableViewCell *cell, NSString *title, NSString *detail,
                PTListStyle style, NSIndexPath *index, BOOL action);
UIView *PTSectionHeading(NSString *title, NSInteger section);
UITableViewCell *PTProfileCard(NSString *action, NSString *summary, NSString *model,
                               NSString *system, NSString *display, NSString *extras);
