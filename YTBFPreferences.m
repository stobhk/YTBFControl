#import "YTBFPreferences.h"

static NSString * const kDomain = @"com.stobhk.ytbfcontrol.preferences";

@implementation YTBFPreferences
+ (instancetype)shared {
    static YTBFPreferences *value;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ value = [YTBFPreferences new]; });
    return value;
}
- (id)valueForKey:(NSString *)key fallback:(id)value {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:[kDomain stringByAppendingFormat:@".%@", key]];
    return stored ?: value;
}
- (BOOL)enabled { return [[self valueForKey:@"enabled" fallback:@NO] boolValue]; }
- (NSInteger)presetSeconds { return [[self valueForKey:@"preset" fallback:@120] integerValue]; }
- (NSInteger)customSeconds { return [[self valueForKey:@"custom" fallback:@0] integerValue]; }
- (BOOL)prebuffer { return [[self valueForKey:@"prebuffer" fallback:@NO] boolValue]; }
- (NSInteger)strategy { return [[self valueForKey:@"strategy" fallback:@0] integerValue]; }
- (BOOL)autoApply { return [[self valueForKey:@"autoApply" fallback:@YES] boolValue]; }
- (NSInteger)effectiveSeconds {
    NSInteger custom = self.customSeconds;
    if (custom > 0) return MAX(5, MIN(1200, custom));
    NSInteger preset = self.presetSeconds;
    NSArray *allowed = @[@60, @120, @180, @300, @600, @1200];
    return [allowed containsObject:@(preset)] ? preset : 120;
}
- (void)saveEnabled:(BOOL)enabled preset:(NSInteger)preset custom:(NSInteger)custom
         prebuffer:(BOOL)prebuffer strategy:(NSInteger)strategy autoApply:(BOOL)autoApply {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSDictionary *values = @{@"enabled": @(enabled), @"preset": @(preset), @"custom": @(MAX(0, MIN(1200, custom))),
                             @"prebuffer": @(prebuffer), @"strategy": @(strategy == 1 ? 1 : 0), @"autoApply": @(autoApply)};
    [values enumerateKeysAndObjectsUsingBlock:^(NSString *key, id value, BOOL *stop) {
        [defaults setObject:value forKey:[kDomain stringByAppendingFormat:@".%@", key]];
    }];
    [defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"YTBFPreferencesDidChange" object:nil];
}
@end
