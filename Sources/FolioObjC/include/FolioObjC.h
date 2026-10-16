#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// A deliberately small Objective-C facade. Uses its own namespace, not Swift's envelope format.
@interface FLPreferences : NSObject
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults namespace:(NSString *)name;
- (nullable NSNumber *)numberForKey:(NSString *)key;
- (nullable NSString *)stringForKey:(NSString *)key;
- (void)setNumber:(NSNumber *)value forKey:(NSString *)key;
- (void)setString:(NSString *)value forKey:(NSString *)key;
- (void)removeKey:(NSString *)key;
@end
NS_ASSUME_NONNULL_END
