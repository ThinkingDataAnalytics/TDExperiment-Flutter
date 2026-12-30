# TDExperiment 示例

示例使用 Flutter 3.44.8。应用先调用 `TDAnalytics.init`，再使用相同的 App ID 和 Server URL 调用 `TDExperiment.initWithConfig`。实验 SDK 会自行启动所需的远程配置。

## 验证首次拉取和重试

1. 输入测试项目参数。分桶 ID 需填写字符串到字符串的 JSON 对象。要验证手动曝光，请在初始化前关闭「读取时自动曝光」。
2. 点击「初始化并拉取」。页面使用 `await TDExperiment.initWithConfig(settings)` 等待首次拉取并解析完成，期间禁用重复初始化。
3. 成功后输入实验参数 Key 并点击「读取参数」。首次网络拉取失败或超时后，也可以读取缓存或默认值。
4. 修改分桶 ID 或请求参数，点击「更新参数并重新拉取」。页面直接调用两个返回 `void` 的参数设置方法，再用 `await TDExperiment.fetch()` 等待结果。重试不会重复初始化。

## 本地联调

示例默认使用本地实验插件和已发布的 `td_remote_config 1.1.0`、`thinking_analytics 3.4.0`。如需同时联调三个插件的源码，将三个仓库放在同级目录，在本目录创建 Git 忽略的 `pubspec_overrides.yaml`。

```yaml
dependency_overrides:
  td_remote_config:
    path: ../../tdremoteconfig-flutter
  thinking_analytics:
    path: ../../flutter-sdk
```

在本目录执行 `flutter pub get` 和 `flutter run`。也可以在启动时传入 `--dart-define=TD_APP_ID=...`、`--dart-define=TD_SERVER_URL=...` 和 `--dart-define=TD_FEATURE_KEY=...`。

iOS 示例使用 SwiftPM。请在 Xcode 中配置自己的签名团队并选用真机。Android 如需指定本机 NDK，可在不纳入 Git 的 `android/local.properties` 中设置 `flutter.ndkVersion`。
