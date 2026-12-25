# YTBFControl

## 1. 这个包是做什么的

YTBFControl（包名 `com.stobhk.ytbfcontrol`）是面向 iOS 版 YouTube（bundle id `com.google.ios.youtube`）的越狱 tweak，用途是尽力调整 YouTube 播放器的前向缓冲目标，改善弱网/起播卡顿时的缓冲表现。装上后在 YouTube「设置」里新增 `YTBFControl` 分类，可开启缓冲控制、选择 60/120/180/300/600/1200 秒预设或 5–1200 秒自定义目标、开启播放前缓冲、切换「智能/优先缓冲」策略、控制是否自动应用到当前播放会话，并在同一页查看注入、HAM/AVPlayer 播放器 hook 与实时缓冲测量等诊断状态。最低系统 iOS 16.5，YouTube 20.50.10 及以上；同时提供标准 rootless 与 Dopamine Roothide 两种安装包。缓冲目标是 best-effort：不绕过 DRM、服务端策略、流长度与内存限制，也不下载或保存媒体文件。产品与技术细节见 [DESIGN.md](./DESIGN.md)。

## 2. 如何编译出 rootless + roothide 双包

### 环境要求

- macOS，已安装 Xcode Command Line Tools（提供 clang、ldid、dpkg-deb 等 Theos 打包链所需工具）。
- 两套 Theos：`~/theos`（上游 Theos，用于出 rootless 包）与 `~/theos-roothide`（roothide 版 Theos，用于出 roothide 包）；两者都必须存在，缺一个 `build.sh` 直接报错退出。
- 如果 Theos 不在默认路径，用环境变量覆盖：`THEOS_ROOTLESS`、`THEOS_ROOTHIDE`。
- 版本号唯一来源是工程根目录的 `control`；`prefs/Resources/Info.plist` 的 `CFBundleShortVersionString`/`CFBundleVersion` 必须与 `control` 的 `Version` 一致。Makefile 的 `before-package` 会校验，不一致直接打包失败。

### 依次执行的命令

```bash
# 1. 进入工程根目录
cd /Users/shm/Documents/VSCode/YTBFControl

# 2. 首次使用时给脚本执行权限
chmod +x build.sh

# 3. 如 Theos 不在默认路径，先导出路径（默认即 ~/theos 与 ~/theos-roothide）
export THEOS_ROOTLESS="$HOME/theos"
export THEOS_ROOTHIDE="$HOME/theos-roothide"

# 4. 一次产出两个 deb
./build.sh

# 5. 查看产物
ls -1 packages/com.stobhk.ytbfcontrol_*.deb
```

`./build.sh` 内部依次执行：

1. 读取 `control` 里的 `Package` 与 `Version`，建立 `packages/` 目录；
2. rootless：`THEOS=~/theos make clean` → `THEOS=~/theos make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless`；
3. roothide：`THEOS=~/theos-roothide make clean` → `THEOS=~/theos-roothide make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide`；
4. 列出本次产物。两个 scheme 各自 `make clean`，不复用对方的 build 目录。

产物命名（`<version>` 取自 `control`）：

- rootless：`packages/com.stobhk.ytbfcontrol_<version>_iphoneos-arm64.deb`
- roothide：`packages/com.stobhk.ytbfcontrol_<version>_iphoneos-arm64e.deb`

只构建单个 scheme 时：

```bash
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless THEOS=~/theos
```
