#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Call only from a background thread. Return NO from progress to stop.
NSString *PDDownload(NSString *request, BOOL (^progress)(NSString *, double));
NS_ASSUME_NONNULL_END
