#import "YTBFSettingsController.h"
#import "YTBFPreferences.h"

@interface YTBFSettingsController ()
@property(nonatomic) BOOL enabled;
@property(nonatomic) NSInteger preset;
@property(nonatomic) NSInteger custom;
@property(nonatomic) BOOL prebuffer;
@property(nonatomic) NSInteger strategy;
@property(nonatomic) BOOL autoApply;
@end

@implementation YTBFSettingsController
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = @"YTBFControl";
        self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
        [self reloadValues];
    }
    return self;
}
- (void)reloadValues {
    YTBFPreferences *p = YTBFPreferences.shared;
    self.enabled = p.enabled; self.preset = p.presetSeconds; self.custom = p.customSeconds;
    self.prebuffer = p.prebuffer; self.strategy = p.strategy; self.autoApply = p.autoApply;
}
- (void)save {
    [YTBFPreferences.shared saveEnabled:self.enabled preset:self.preset custom:self.custom
                              prebuffer:self.prebuffer strategy:self.strategy autoApply:self.autoApply];
    [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 2 ? 5 : 3; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"缓冲控制";
    if (section == 1) return @"播放行为";
    return @"运行诊断";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"请先打开“启用缓冲控制”。时长是播放器的缓冲目标，不保证实际预取到该秒数。";
    if (section == 1) return @"播放前缓冲最多等待 8 秒；效果取决于 YouTube 当前播放器实现。";
    return @"这些状态由插件写入应用偏好，不依赖 macOS 控制台是否显示 NSLog。播放视频后返回此页查看。";
}
- (UITableViewCell *)switchCell:(NSString *)title detail:(NSString *)detail on:(BOOL)on tag:(NSInteger)tag {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text = title; cell.detailTextLabel.text = detail;
    UISwitch *control = [UISwitch new]; control.on = on; control.tag = tag;
    [control addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = control; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell;
    if (indexPath.section == 0 && indexPath.row == 0) {
        cell = [self switchCell:@"启用缓冲控制" detail:nil on:self.enabled tag:1];
    } else if (indexPath.section == 0 && indexPath.row == 1) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.textLabel.text = @"缓冲时长";
        NSString *duration = self.custom ? [NSString stringWithFormat:@"自定义 · %ld 秒", (long)self.custom] : [NSString stringWithFormat:@"%ld 秒", (long)self.preset];
        cell.detailTextLabel.text = self.enabled ? duration : @"未启用 · 打开缓冲控制后生效";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 0) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.textLabel.text = @"自定义缓冲时长";
        cell.detailTextLabel.text = self.enabled ? (self.custom ? [NSString stringWithFormat:@"%ld 秒", (long)self.custom] : @"未设置") : @"未启用";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 1 && indexPath.row == 0) {
        cell = [self switchCell:@"播放前缓冲" detail:@"最多预缓冲 8 秒后开始播放" on:self.prebuffer tag:2];
    } else if (indexPath.section == 1 && indexPath.row == 1) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.textLabel.text = @"缓冲策略"; cell.detailTextLabel.text = self.strategy ? @"优先缓冲" : @"智能";
        cell.detailTextLabel.text = [cell.detailTextLabel.text stringByAppendingString:@" · 依播放器支持"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 1) {
        cell = [self switchCell:@"自动应用" detail:@"关闭后配置仅保存，不下发到当前播放" on:self.autoApply tag:3];
    } else {
        NSArray<NSString *> *keys = @[@"injected", @"ytPlayer", @"hamPlayer", @"hamBufferApplied", @"avplayerItem"];
        NSArray<NSString *> *titles = @[@"插件已注入", @"YouTube 播放器 hook", @"HAM 播放器 hook", @"HAM 缓冲配置", @"AVPlayer item hook"];
        NSString *key = keys[indexPath.row];
        NSString *preferenceKey = [@"com.stobhk.ytbfcontrol.diag." stringByAppendingString:key];
        BOOL active = [NSUserDefaults.standardUserDefaults boolForKey:preferenceKey];
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.textLabel.text = titles[indexPath.row];
        if (indexPath.row == 1 || indexPath.row == 2) {
            NSString *installedKey = [@"com.stobhk.ytbfcontrol.diag." stringByAppendingString:(indexPath.row == 1 ? @"ytPlayerInstalled" : @"hamPlayerInstalled")];
            BOOL installed = [NSUserDefaults.standardUserDefaults boolForKey:installedKey];
            cell.detailTextLabel.text = active ? @"已触发" : (installed ? @"已安装 · 尚未触发" : @"未找到类/方法");
        } else if (indexPath.row == 3) {
            BOOL installed = [NSUserDefaults.standardUserDefaults boolForKey:@"com.stobhk.ytbfcontrol.diag.hamLoaderInstalled"];
            cell.detailTextLabel.text = active ? @"HAM 预读目标已写入" : (installed ? @"loader 已安装 · 尚未写入" : @"未找到 HAM ABR loader");
        } else if (indexPath.row == 4) {
            BOOL installed = [NSUserDefaults.standardUserDefaults boolForKey:@"com.stobhk.ytbfcontrol.diag.avplayerInstalled"];
            cell.detailTextLabel.text = active ? @"已触发" : (installed ? @"已安装 · 尚未观察到 item" : @"未安装");
        } else {
            cell.detailTextLabel.text = active ? @"已触发" : @"尚未触发";
        }
        if (indexPath.row == 0) {
            NSString *version = [NSUserDefaults.standardUserDefaults stringForKey:@"com.stobhk.ytbfcontrol.diag.version"] ?: @"未知";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", cell.detailTextLabel.text, version];
        }
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    if (indexPath.section < 2) {
        cell.userInteractionEnabled = (indexPath.section == 0 && indexPath.row == 0) || self.enabled;
        cell.textLabel.enabled = cell.userInteractionEnabled; cell.detailTextLabel.enabled = cell.userInteractionEnabled;
        if ([cell.accessoryView isKindOfClass:UISwitch.class]) ((UISwitch *)cell.accessoryView).enabled = self.enabled || (indexPath.section == 0 && indexPath.row == 0);
    }
    return cell;
}
- (void)switchChanged:(UISwitch *)sender {
    if (sender.tag == 1) self.enabled = sender.on;
    if (sender.tag == 2) self.prebuffer = sender.on;
    if (sender.tag == 3) self.autoApply = sender.on;
    [self save];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 1) {
        NSArray *items = @[@"60 秒", @"120 秒", @"180 秒", @"300 秒", @"600 秒", @"1200 秒"];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"缓冲时长" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        NSArray *values = @[@60, @120, @180, @300, @600, @1200];
        [items enumerateObjectsUsingBlock:^(NSString *title, NSUInteger idx, BOOL *stop) {
            [alert addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                self.preset = [values[idx] integerValue]; self.custom = 0; [self save];
            }]];
        }];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (indexPath.section == 0 && indexPath.row == 2) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义缓冲时长" message:@"请输入 5–1200 秒；留空则使用预设值。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.keyboardType = UIKeyboardTypeNumberPad; field.placeholder = @"5–1200"; if (self.custom) field.text = [NSString stringWithFormat:@"%ld", (long)self.custom]; }];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *text = alert.textFields.firstObject.text;
            NSInteger value = text.length ? text.integerValue : 0;
            if (text.length && (value < 5 || value > 1200)) {
                UIAlertController *error = [UIAlertController alertControllerWithTitle:@"数值超出范围" message:@"请输入 5 到 1200 之间的整数。" preferredStyle:UIAlertControllerStyleAlert];
                [error addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:error animated:YES completion:nil]; return;
            }
            self.custom = value; [self save];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (indexPath.section == 1 && indexPath.row == 1) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"缓冲策略" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        [alert addAction:[UIAlertAction actionWithTitle:@"智能" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { self.strategy = 0; [self save]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"优先缓冲" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { self.strategy = 1; [self save]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end
