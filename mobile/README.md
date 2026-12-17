# 合家里 · Flutter 客户端

[客户端架构](../docs/05-客户端设计/客户端架构.md) · [视觉协作](../docs/05-客户端设计/视觉协作与迁移.md)

当前为 Android 和 iOS 共享的本地预览工程。五个入口、分页面选餐、半份调节与草稿离开提示可交互。厨房、采购和个人资料仅演示页面框架。预览以进程内数据运行，未连接家庭服务、推送或设备凭据。关闭应用会丢失草稿。应用 ID 暂为 com.treak01.hejiali，正式签名前复核。

## 本机检查

本次使用 Flutter 3.50.3、Dart 3.14.3。将 Flutter SDK 的 bin 目录加入当前终端的 PATH。从仓库根目录执行以下 PowerShell 命令。

```powershell
Set-Location mobile
flutter.bat pub get --offline
flutter.bat analyze --no-pub
flutter.bat test --no-pub --reporter expanded
```

缺少缓存时使用联网的 flutter.bat pub get。上述组件测试不要求连接 Android 或 iOS 设备。Android 调试需要 Android SDK，iOS 构建需要配置 Xcode 的 Mac。不要提交本机 SDK 路径、签名凭据或设备数据。

## 开发分工

- lib/app 负责五页装配、拦截离开和弹窗。lib/design 管理公共主题。
- lib/features/ordering/contract 定义展示模型与导航意图。application 处理预览状态，presentation 只消费状态和回调。
- test 检查各页餐次、草稿与窄屏。后续接真实服务时使用稳定 meal_id 替换演示枚举，按身份隔离，接入已冻结的 v1.1.0 契约。
