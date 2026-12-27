#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Call on the serial resolver thread. Every metadata connection binds to Wi-Fi.
NSString *PDResolve(NSString *request, uint32_t interfaceIndex, BOOL (^cancelled)(void));
NS_ASSUME_NONNULL_END
