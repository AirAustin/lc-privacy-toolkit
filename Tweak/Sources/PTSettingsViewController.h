#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface PTSettingsViewController : UITableViewController <UIDocumentPickerDelegate>
@property (nonatomic, weak, nullable) UIWindow *previousKeyWindow;

@end

NS_ASSUME_NONNULL_END
