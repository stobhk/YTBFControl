# YTBFControl

YTBFControl 是面向 YouTube iOS 客户端的越狱缓冲控制插件设计。目标环境为 iOS 16.5 及以上、YouTube 20.50.10 及以上，并分别支持标准 rootless 与 Dopamine Roothide。

## 当前阶段

仓库包含 Theos tweak 源码与规格。设置入口通过 YouTube 的设置分类接口注册，位置参考 YTUHD；播放控制目前有 AVPlayer best-effort 路径，并输出 YouTube Player/HAM 路径诊断日志。私有播放器的缓冲接口仍未在目标设备验证。

构建标准 rootless 包：`make package THEOS=/path/to/theos`。Roothide 请使用对应的 Roothide Theos 工具链单独清理并构建（不要复用 rootless 的 build 目录）；参见设计文档中的双产物说明。

详细设计见 [DESIGN.md](./DESIGN.md)。

