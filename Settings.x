#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "YTBFPreferences.h"

static const NSInteger YTBFSettingsCategory = 'ytbf';

@interface YTSettingsViewController : UIViewController
- (void)setSectionItems:(NSArray *)items forCategory:(NSInteger)category title:(NSString *)title icon:(id)icon titleDescription:(NSString *)description headerHidden:(BOOL)hidden;
- (void)setSectionItems:(NSArray *)items forCategory:(NSInteger)category title:(NSString *)title titleDescription:(NSString *)description headerHidden:(BOOL)hidden;
- (void)pushViewController:(UIViewController *)controller;
- (void)reloadData;
- (id)parentResponder;
@end
@interface YTSettingsSectionItem : NSObject
+ (instancetype)switchItemWithTitle:(NSString *)title titleDescription:(NSString *)description accessibilityIdentifier:(NSString *)identifier switchOn:(BOOL)on switchBlock:(BOOL (^)(id, BOOL))block settingItemId:(NSInteger)itemId;
+ (instancetype)itemWithTitle:(NSString *)title titleDescription:(NSString *)description accessibilityIdentifier:(NSString *)identifier detailTextBlock:(NSString *(^)(void))detail selectBlock:(BOOL (^)(id, NSUInteger))select;
+ (instancetype)checkmarkItemWithTitle:(NSString *)title titleDescription:(NSString *)description selectBlock:(BOOL (^)(id, NSUInteger))select;
@end
@interface YTSettingsPickerViewController : UIViewController
- (instancetype)initWithNavTitle:(NSString *)title pickerSectionTitle:(NSString *)section rows:(NSArray *)rows selectedItemIndex:(NSInteger)index parentResponder:(id)responder;
@end
@interface YTSettingsGroupData : NSObject
@property(nonatomic, readonly) NSInteger type;
- (NSArray<NSNumber *> *)orderedCategories;
@end
@interface YTAppSettingsPresentationData : NSObject
+ (NSArray<NSNumber *> *)settingsCategoryOrder;
@end
@interface YTSettingsSectionItemManager : NSObject
- (void)updateSectionForCategory:(NSUInteger)category withEntry:(id)entry;
@end

static void YTBFSave(BOOL enabled, NSInteger preset, NSInteger custom, BOOL prebuffer, NSInteger strategy, BOOL autoApply) {
    [YTBFPreferences.shared saveEnabled:enabled preset:preset custom:custom prebuffer:prebuffer strategy:strategy autoApply:autoApply];
}

%hook YTAppSettingsPresentationData
+ (NSArray<NSNumber *> *)settingsCategoryOrder {
    NSArray *order = %orig;
    NSMutableArray *updated = [order mutableCopy] ?: [NSMutableArray array];
    [updated removeObject:@(YTBFSettingsCategory)];
    [updated insertObject:@(YTBFSettingsCategory) atIndex:0];
    return updated;
}
%end

%hook YTSettingsGroupData
- (NSArray<NSNumber *> *)orderedCategories {
    NSArray *categories = %orig;
    if (self.type != 1) return categories;
    NSMutableArray *updated = [categories mutableCopy] ?: [NSMutableArray array];
    [updated removeObject:@(YTBFSettingsCategory)];
    [updated insertObject:@(YTBFSettingsCategory) atIndex:0];
    return updated;
}
%end

%hook YTSettingsSectionItemManager
- (void)updateSectionForCategory:(NSUInteger)category withEntry:(id)entry {
    if (category != (NSUInteger)YTBFSettingsCategory) { %orig; return; }
    // This callback is for constructing the selected category's rows. Never push
    // a controller here: doing so navigates immediately when Settings is opened.
    YTSettingsViewController *settings = [self valueForKey:@"_settingsViewControllerDelegate"];
    YTBFPreferences *p = YTBFPreferences.shared;
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:[%c(YTSettingsSectionItem) switchItemWithTitle:@"启用缓冲控制" titleDescription:@"开启后，尝试调整 YouTube 播放器的前向缓冲目标。" accessibilityIdentifier:@"YTBFEnabled" switchOn:p.enabled switchBlock:^BOOL(id cell, BOOL value) {
        YTBFPreferences *q = YTBFPreferences.shared; YTBFSave(value, q.presetSeconds, q.customSeconds, q.prebuffer, q.strategy, q.autoApply); return YES;
    } settingItemId:0]];
    [rows addObject:[%c(YTSettingsSectionItem) itemWithTitle:@"缓冲时长" titleDescription:@"这是播放器的缓冲目标，不保证实际预取到该秒数。" accessibilityIdentifier:@"YTBFPreset" detailTextBlock:^NSString *{ return [NSString stringWithFormat:@"%ld 秒", (long)YTBFPreferences.shared.effectiveSeconds]; } selectBlock:^BOOL(id cell, NSUInteger index) {
        NSArray *values = @[@60,@120,@180,@300,@600,@1200]; NSMutableArray *choices = [NSMutableArray array];
        [values enumerateObjectsUsingBlock:^(NSNumber *n, NSUInteger i, BOOL *stop) { [choices addObject:[%c(YTSettingsSectionItem) checkmarkItemWithTitle:[NSString stringWithFormat:@"%@ 秒", n] titleDescription:nil selectBlock:^BOOL(id c, NSUInteger a) { YTBFPreferences *q=YTBFPreferences.shared; YTBFSave(q.enabled,n.integerValue,0,q.prebuffer,q.strategy,q.autoApply); [settings reloadData]; return YES; }]]; }];
        YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:@"缓冲时长" pickerSectionTitle:nil rows:choices selectedItemIndex:[values indexOfObject:@(YTBFPreferences.shared.presetSeconds)] parentResponder:[settings parentResponder]]; [settings pushViewController:picker]; return YES;
    }]];
    [rows addObject:[%c(YTSettingsSectionItem) itemWithTitle:@"自定义缓冲时长" titleDescription:@"5～1200 秒；设为 0 时使用上方预设" accessibilityIdentifier:@"YTBFCustomDuration" detailTextBlock:^NSString *{ NSInteger n=YTBFPreferences.shared.customSeconds; return n ? [NSString stringWithFormat:@"%ld 秒",(long)n] : @"未设置"; } selectBlock:^BOOL(id cell, NSUInteger index) {
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"自定义缓冲时长" message:@"请输入 5～1200 秒，输入 0 使用预设时长" preferredStyle:UIAlertControllerStyleAlert]; [alert addTextFieldWithConfigurationHandler:^(UITextField *f){ f.keyboardType=UIKeyboardTypeNumberPad; f.text=[NSString stringWithFormat:@"%ld",(long)YTBFPreferences.shared.customSeconds]; }];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]]; [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ NSInteger n=alert.textFields.firstObject.text.integerValue; if(n==0 || (n>=5 && n<=1200)){ YTBFPreferences *q=YTBFPreferences.shared; YTBFSave(q.enabled,q.presetSeconds,n,q.prebuffer,q.strategy,q.autoApply); } }]]; [settings presentViewController:alert animated:YES completion:nil]; return YES;
    }]];
    [rows addObject:[%c(YTSettingsSectionItem) switchItemWithTitle:@"播放前缓冲" titleDescription:@"最多等待 8 秒积累可播放缓冲后开始播放；取决于 YouTube 当前播放器路径。" accessibilityIdentifier:@"YTBFPrebuffer" switchOn:p.prebuffer switchBlock:^BOOL(id cell, BOOL value){ YTBFPreferences *q=YTBFPreferences.shared; YTBFSave(q.enabled,q.presetSeconds,q.customSeconds,value,q.strategy,q.autoApply); return YES; } settingItemId:0]];
    [rows addObject:[%c(YTSettingsSectionItem) itemWithTitle:@"缓冲策略" titleDescription:nil accessibilityIdentifier:@"YTBFStrategy" detailTextBlock:^NSString *{ return YTBFPreferences.shared.strategy ? @"优先缓冲" : @"智能"; } selectBlock:^BOOL(id cell, NSUInteger index){
        NSArray *names=@[@"智能",@"优先缓冲"]; NSMutableArray *choices=[NSMutableArray array]; [names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop){ [choices addObject:[%c(YTSettingsSectionItem) checkmarkItemWithTitle:name titleDescription:nil selectBlock:^BOOL(id c, NSUInteger a){ YTBFPreferences *q=YTBFPreferences.shared; YTBFSave(q.enabled,q.presetSeconds,q.customSeconds,q.prebuffer,i,q.autoApply); [settings reloadData]; return YES; }]]; }];
        YTSettingsPickerViewController *picker=[[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:@"缓冲策略" pickerSectionTitle:nil rows:choices selectedItemIndex:YTBFPreferences.shared.strategy parentResponder:[settings parentResponder]]; [settings pushViewController:picker]; return YES;
    }]];
    [rows addObject:[%c(YTSettingsSectionItem) switchItemWithTitle:@"自动应用" titleDescription:@"关闭后仅保存设置，不主动更新当前已创建的播放器配置。" accessibilityIdentifier:@"YTBFAutoApply" switchOn:p.autoApply switchBlock:^BOOL(id cell, BOOL value){ YTBFPreferences *q=YTBFPreferences.shared; YTBFSave(q.enabled,q.presetSeconds,q.customSeconds,q.prebuffer,q.strategy,value); return YES; } settingItemId:0]];
    NSArray *diagKeys = @[@"injected", @"ytPlayer", @"hamPlayer", @"hamBufferApplied", @"avplayerItem", @"bufferMeasuredSeconds"];
    NSArray *diagTitles = @[@"插件已注入", @"YouTube 播放器 hook", @"HAM 播放器 hook", @"HAM 缓冲配置", @"AVPlayer item hook", @"实时缓冲测量"];
    NSArray *installedKeys = @[@"", @"ytPlayerInstalled", @"hamPlayerInstalled", @"hamLoaderInstalled", @"avplayerInstalled", @""];
    NSArray *diagHints = @[@"", @"已安装 · 尚未触发", @"已安装 · 尚未触发", @"loader 已安装 · 尚未写入", @"已安装 · 尚未观察到 item", @""];
    for (NSUInteger i = 0; i < diagKeys.count; i++) {
        NSString *key = diagKeys[i], *title = diagTitles[i], *installedKey = installedKeys[i], *hint = diagHints[i];
        NSString *(^detailBlock)(void) = ^NSString *{
            NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
            BOOL active = [d boolForKey:[@"com.stobhk.ytbfcontrol.diag." stringByAppendingString:key]];
            NSString *result;
            if (i == 0) result = active ? @"已触发" : @"尚未触发";
            else if (i == 5) result = [[d stringForKey:@"com.stobhk.ytbfcontrol.diag.bufferMeasurement"] isEqualToString:@"measured"]
                ? [NSString stringWithFormat:@"实测已缓冲 %.1f 秒", [d doubleForKey:@"com.stobhk.ytbfcontrol.diag.bufferMeasuredSeconds"]]
                : @"当前 HAM item 未提供可读取的缓冲区间";
            else if (i == 3) {
                if (active) {
                    NSString *phase = [d stringForKey:@"com.stobhk.ytbfcontrol.diag.hamBufferPhase"];
                    NSInteger seconds = [d integerForKey:@"com.stobhk.ytbfcontrol.diag.hamRequestedSeconds"];
                    result = [phase isEqualToString:@"before-load"]
                        ? [NSString stringWithFormat:@"字段写入 · load 前 · %ld 秒目标", (long)seconds]
                        : [NSString stringWithFormat:@"字段写入 · load 后（可能太迟）· %ld 秒目标", (long)seconds];
                } else result = [d boolForKey:[@"com.stobhk.ytbfcontrol.diag." stringByAppendingString:installedKey]] ? hint : @"未找到 HAM ABR loader / 配置对象";
            }
            else result = active ? @"已触发" : ([d boolForKey:[@"com.stobhk.ytbfcontrol.diag." stringByAppendingString:installedKey]] ? hint : @"未找到类/方法");
            if (i == 0) result = [result stringByAppendingFormat:@" · %@", [d stringForKey:@"com.stobhk.ytbfcontrol.diag.version"] ?: @"未知"];
            return result;
        };
        [rows addObject:[%c(YTSettingsSectionItem) itemWithTitle:title titleDescription:nil accessibilityIdentifier:[@"YTBFDiag-" stringByAppendingString:key] detailTextBlock:detailBlock selectBlock:^BOOL(id cell, NSUInteger index) {
            UIAlertController *tip = [UIAlertController alertControllerWithTitle:title message:detailBlock() ?: @"无诊断内容" preferredStyle:UIAlertControllerStyleActionSheet];
            [tip addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
            UIPopoverPresentationController *popover = tip.popoverPresentationController;
            if (popover) { popover.sourceView = (UIView *)cell; popover.sourceRect = [(UIView *)cell bounds]; popover.permittedArrowDirections = UIPopoverArrowDirectionAny; }
            [settings presentViewController:tip animated:YES completion:nil];
            return YES;
        }]];
    }
    [rows addObject:[%c(YTSettingsSectionItem) itemWithTitle:nil titleDescription:@"运行状态写入 YouTube 偏好；播放视频后返回此页查看诊断结果。" accessibilityIdentifier:@"YTBFDiagFooter" detailTextBlock:nil selectBlock:nil]];
    SEL modern=@selector(setSectionItems:forCategory:title:icon:titleDescription:headerHidden:);
    if ([settings respondsToSelector:modern]) [settings setSectionItems:rows forCategory:YTBFSettingsCategory title:@"YTBFControl" icon:nil titleDescription:nil headerHidden:YES];
    else if ([settings respondsToSelector:@selector(setSectionItems:forCategory:title:titleDescription:headerHidden:)]) [settings setSectionItems:rows forCategory:YTBFSettingsCategory title:@"YTBFControl" titleDescription:nil headerHidden:YES];
}
%end
