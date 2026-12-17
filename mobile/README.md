# 合家里 · Flutter 预览 0.2.0

[客户端架构](../docs/05-客户端设计/客户端架构.md) · [视觉协作](../docs/05-客户端设计/视觉协作与迁移.md) · [模拟接口](../api/README.md)

第一轮只验证两个测试成员、白米饭一个按份菜谱的跨页流程。数据仅用于演示。没有接入正式服务器、真实登录、照片或通知。当前包名 com.treak01.hejiali，构建号 2。

## 在手机上试一顿饭

1. 默认独立预览，当前为小林。大厅点“预订明天早餐”，按“加入”选择 1 份，输入备注后点“提交点餐”。
2. 进入“我的”选阿远。回点餐，先加半份至 1.5 份，再按“加入”和“提交点餐”。确认家人已点显示 2 票、共 2.5 份。调量本身不会选中菜品。
3. 切回小林，进入厨房，明确选“明天早餐”，查看两人的备注及份数，再点“确认菜单”。各页独立记忆餐次，也可从卡片进入对应采购。
4. 采购页选同一餐，查看大米 187.5 g。两个人都能标记已买，购买人可以撤销。若追加用量，采购页显示复核提示。掌勺可开饭、取消开饭，大厅可结束用餐。

独立预览不会联网。数据保存在内存中，关闭应用后重置。切换到其他页面前有未提交改动时可以保留、丢弃或取消。保留的草稿按身份和餐次隔离。确认切换数据来源后会清空独立预览，连接失败时保留原数据。

## 可选的本机 HTTP 联调

电脑端从仓库根目录启动 npm.cmd --prefix api start。调试 Android 设备通过 USB 连接电脑后执行 adb reverse tcp:8173 tcp:8173。手机进入“我的”选择“连接本机模拟服务”。使用独立的新模拟进程，默认联调用今天午餐。外部变化通过右上角刷新读取。联调结束可执行 adb reverse --remove tcp:8173，停止模拟进程。

该入口仅用于自带的 v1.1 测试服务，固定回环地址，两个虚构身份为 chef 与 guest。调试清单只为回环地址开放明文 HTTP。不要接入真实家庭或公开端口。联调适配器仅识别默认三餐、两个样例身份和 rice1 修订，其他菜谱不在本阶段支持范围。断网只复用原请求键重试一次，结果不确定时需手动刷新核对。跨进程持久化和自动同步留待正式开发。

## 本机检查

使用 Flutter 3.50.3、Dart 3.14.3。将 SDK 的 bin 目录加入终端路径。在仓库根目录准备模拟服务依赖后进入 mobile。

```powershell
npm.cmd --prefix api ci --ignore-scripts
Set-Location mobile
flutter.bat pub get --offline
flutter.bat analyze --no-pub
flutter.bat test --no-pub --reporter expanded
dart.bat tool/meal_smoke.dart
flutter.bat build apk --debug --no-pub
```

首次缺少缓存时改用联网的 flutter.bat pub get。meal_smoke.dart 分别验证内存实现和自动创建的随机端口模拟服务，退出时关闭该测试进程，不修改正在运行的模拟服务。Android 构建需要 SDK，iOS 构建需要 Mac 及 Xcode。

## 代码分工

lib/domain 定义餐桌模型和数据访问契约。lib/data 下的 local_table 与 mock_table 分别提供本地和回环 HTTP 模拟。lib/features/ordering/application 维护分餐草稿、身份与刷新状态。lib/app 装配导航和用餐页面。lib/features/ordering/presentation 仅消费展示数据和回调。lib/design 维护主题。