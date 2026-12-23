#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface YTBFPreferences : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) BOOL enabled;
@property(nonatomic, readonly) NSInteger presetSeconds;
@property(nonatomic, readonly) NSInteger customSeconds;
@property(nonatomic, readonly) BOOL prebuffer;
@property(nonatomic, readonly) NSInteger strategy; // 0 smart, 1 prefer buffering
@property(nonatomic, readonly) BOOL autoApply;
- (NSInteger)effectiveSeconds;
- (void)saveEnabled:(BOOL)enabled preset:(NSInteger)preset custom:(NSInteger)custom
         prebuffer:(BOOL)prebuffer strategy:(NSInteger)strategy autoApply:(BOOL)autoApply;
@end

NS_ASSUME_NONNULL_END
