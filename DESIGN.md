# YTBFControl 产品与技术设计

## 1. 目标与边界

- 注入目标：YouTube iOS（bundle id 预期为 `com.google.ios.youtube`），版本 `20.50.10+`。
- 最低系统：iOS 16.5。架构按 arm64/arm64e 设备构建。
- 越狱：标准 rootless 与 Dopamine Roothide。两个环境分别产出安装包；共用业务逻辑与 UI 源码。
- 产品目标：在 YouTube「设置」中添加 `YTBFControl` 入口，提供缓冲控制设置，并让设置能作用于后续/当前播放会话。
- 不做：修改 YouTube 登录、广告、DRM、账号或网络认证；不下载/保存媒体文件。缓冲只针对 YouTube 自身正常播放管线。

## 2. 设置项与默认值

| 设置 | 类型 | 默认值 | 规则/行为 |
|---|---|---:|---|
| 启用缓冲控制 | 开关 | 关 | 关时不改动播放器缓冲行为 |
| 缓冲时长 | 枚举秒数 | 120 秒 | 60/120/180/300/600/1200；选择预设时清除自定义覆盖 |
| 自定义缓冲时长 | 整数秒 | 空（使用预设） | 输入范围 5–1200；保存时钳制到范围。输入有效值后优先于预设 |
| 播放前缓冲 | 开关 | 关 | 仅在插件能识别并控制当前播放会话时生效；最多等待目标时长，失败/超时不得永久阻塞播放 |
| 缓冲策略 | 枚举 | 智能 | 智能 / 优先缓冲 |
| 自动应用 | 开关 | 开 | 开启后设置变更立即下发到当前会话和后续会话；关闭后编辑值仅保存，需显式“应用”或重启播放会话 |

若产品希望“自动应用”默认关闭，可在 UI/产品确认阶段再改；此规格采用开，减少配置与实际播放不一致的情况。

### 语义

- **缓冲时长**表示播放器尽力维持的前向媒体缓冲目标，不是保证下载时长或缓存容量。受 YouTube 自身播放器、网络、可用内存、视频长度和系统调度限制，可能达不到目标。
- **智能**：应用目标但遵循播放器/网络状态，避免在带宽不足时无休止预取；根据连续缓冲/吞吐情况退让，优先维持播放稳定。
- **优先缓冲**：在 YouTube 播放管线允许时更积极地向目标缓冲量推进；依然受系统与播放器的硬限制，不绕过 DRM 或服务端策略。
- **播放前缓冲**：播放请求开始后先积累目标缓冲，再继续播放；若检测不到可靠缓冲进度/超时，则立即恢复播放并记录诊断状态。仅设置 AVPlayer 的 `preferredForwardBufferDuration` 不足以证明 YouTube 播放器会执行此行为。

## 3. 交互设计

YouTube「设置」增加一行 `YTBFControl`，使用原生设置列表样式。进入二级页面：

1. 启用缓冲控制（开关）
2. 缓冲时长（单选列表：60、120、180、300、600、1200 秒）
3. 自定义缓冲时长（数字键盘、秒；5–1200）
4. 播放前缓冲（开关）
5. 缓冲策略（单选：智能、优先缓冲；默认智能）
6. 自动应用（开关）

预设与自定义值互斥：点预设清除自定义值；保存自定义秒数后显示“自定义 · N 秒”，同时保留上次预设供用户快速切回。缓冲控制关闭时其余项目保留并禁用/淡化，不删除配置。

## 4. 组件架构

```text
YouTube Settings UI hook ──> SettingsModel ──> versioned PlayerAdapter
                                  │                    │
                                  └── PreferenceStore  └── playback session hooks
```

- **注入入口**：仅匹配 YouTube bundle id；不在其他进程安装 hooks。
- **Settings UI hook**：通过 YouTube 的 `YTAppSettingsPresentationData` / `YTSettingsGroupData` 分类顺序和 `YTSettingsSectionItemManager` 注册入口，分类置顶；选中分类后直接 push 完整 YTBFControl 功能页，不增加同名中间行。
- **SettingsModel**：校验选项、处理预设/自定义优先级、归一化配置和即时应用。
- **PreferenceStore**：通过 YouTube 进程内 `NSUserDefaults` 独立 namespace（如 `YTBFControl`）保存；不写 `/var/jb` 固定路径，避免 Roothide 随机 jbroot 问题。设置只存用户偏好，不存视频/账号数据。
- **PlayerAdapter**：AVPlayer 路径设置 `preferredForwardBufferDuration`。HAM 路径在 `MLServerABRLoader` 初始化前，将可写的 `YTIMediaCommonConfig` dynamic/server readahead 目标调整为设置秒数，并用诊断状态报告 KVC 写入结果。私有字段、实际请求与灰条表现仍需在 YouTube 20.50.10+ 实机验证；该设置不绕过服务端、流长度或内存限制。
- **运行时防护**：类/selector/类型检查；未知版本禁用播放器 hooks，仅保留设置 UI 和配置；hook 异常不阻止播放。

## 5. 版本与兼容方案

- iOS deployment target：16.5；对较新系统使用弱链接/可用性检查，不依赖特定私有符号存在。
- YouTube：最低版本 20.50.10。版本号来自 bundle metadata；新版本默认进入兼容性探测，不因版本号更高就推定私有 API 不变。
- 设置 UI 与播放器控制分别设兼容状态：例如 `settingsSupported`、`bufferAdapterSupported`。这样可以显示菜单但清楚提示“当前 YouTube 版本暂不支持播放器控制”。
- 需要在真实 YouTube 20.50.10 及目标新版本上确认：设置列表宿主、播放器类簇、播放状态生命周期、前向缓冲量的真实单位/语义、切换视频时是否重置、后台/画中画行为。

## 6. Rootless / Roothide 构建与安装

维护一套源码、两种构建产物：

1. **标准 rootless**：使用上游 Theos `THEOS_PACKAGE_SCHEME=rootless`；部署目标 iOS 15+，因此覆盖 iOS 16.5。由 Theos 处理 `/var/jb` 安装前缀与 rpath。
2. **Roothide**：使用 roothide 适配的 Theos/工具链及其 tweak 开发约定单独构建。不得假设标准 rootless `.deb` 可直接在 Roothide 上运行；Roothide jbroot 路径会动态变化。

共享源码中避免硬编码 jailbreak 路径；配置写入 app sandbox。两个包使用相同 package identifier 但分别构建/发布，文件名清楚标识 `rootless` / `roothide`，避免用户误装。过滤 plist 只匹配 YouTube bundle id。包依赖需按各构建目标/注入环境设定，不依赖未确认存在的 tweak framework。

## 7. 验收标准

- 注入范围仅为 `com.google.ios.youtube`；iOS 16.5 上可加载，其他符合 target 的 iOS 版本优雅降级。
- YouTube 20.50.10 上菜单/六项配置均可显示、保存、重启后恢复；非法自定义值在 5–1200 内被校验。
- 选择预设和自定义值时优先级符合第 2 节；自动应用开关语义正确。
- 已验证的 PlayerAdapter 能观测实际播放器缓冲行为；无支持适配器时 UI 显示未支持，不宣称控制已生效。
- 播放前缓冲在达标、取消、网络失败、切换视频和超时各路径都能继续播放，不产生永久等待。
- 分别在标准 rootless 和 Dopamine Roothide 设备安装/卸载；卸载不遗留固定 rootfs 路径文件。
- 至少覆盖 YouTube 20.50.10 与一个更新版本，以及 iOS 16.5 和一个更新系统版本。

## 8. 主要风险与待验证项

1. **最大风险：YouTube 私有播放器实现未公开且会变动。** 当前没有 IPA、运行时类转储或目标设备可供验证，因此 AVPlayer adapter 是否命中目标播放链路尚未确认。
2. **菜单注入也是私有 UI 集成。** YouTube 可能重构设置页面，需做按版本适配和失败关闭。
3. **“1200 秒缓冲”可能并不现实。** 内容长度、流媒体分片、内存、带宽和 YouTube 自身上限都会限制实际缓冲。
4. **RootHide 不是简单的 rootless 标签。** 需按 Roothide 开发者约定构建、安装并实机验证注入。

## 参考（一手资料）

- [Theos Rootless 文档](https://theos.dev/docs/rootless)：rootless 包装、rpath、iOS 15+ 与构建 scheme。
- [roothide Developer 接口文档](https://github.com/roothide/Developer/blob/main/interface.md)：Roothide `jbroot`/`rootfs` API 与路径约定。
- [Dopamine 官方仓库](https://github.com/opa334/Dopamine)：Dopamine 越狱兼容范围与项目状态。

