#import "PDSnapshotModel.h"

void PDNativeMarkers(NSMutableArray *out, NSString *token, BOOL writeClipboard);
void PDMarker(NSMutableArray *out, NSString *key, NSString *name, id value);
NSHTTPCookie *PDTestCookie(NSString *name, NSString *token);
NSString *PDCookieToken(NSArray<NSHTTPCookie *> *cookies, NSString *name);
NSString *PDWebMarkerScript(void);
