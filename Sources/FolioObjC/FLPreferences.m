#import "FolioObjC.h"
@implementation FLPreferences {
    NSUserDefaults *_defaults;
    NSString *_prefix;
}
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults namespace:(NSString *)name {
    if ((self = [super init])) {
        _defaults = defaults;
        _prefix = [NSString stringWithFormat:@"folio.objc.%lu:%@.", (unsigned long)name.length, name];
    }
    return self;
}
- (nullable NSNumber *)numberForKey:(NSString *)key {
    id value = [_defaults objectForKey:[_prefix stringByAppendingString:key]];
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}
- (nullable NSString *)stringForKey:(NSString *)key {
    id value = [_defaults objectForKey:[_prefix stringByAppendingString:key]];
    return [value isKindOfClass:NSString.class] ? value : nil;
}
- (void)setNumber:(NSNumber *)value forKey:(NSString *)key { [_defaults setObject:value forKey:[_prefix stringByAppendingString:key]]; }
- (void)setString:(NSString *)value forKey:(NSString *)key { [_defaults setObject:value forKey:[_prefix stringByAppendingString:key]]; }
- (void)removeKey:(NSString *)key { [_defaults removeObjectForKey:[_prefix stringByAppendingString:key]]; }
@end
