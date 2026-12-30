# ThinkingData Flutter 实验 SDK

`td_experiment` 用于拉取实验、读取参数和上报曝光。插件通过平台通道调用原生 SDK，实验分组、缓存和曝光去重沿用原生实现。

| 平台 | 实验 SDK | 原生远程配置 | 原生埋点 |
| --- | --- | --- | --- |
| Android API 21 及以上 | TDExperiment 1.0.2 | TDRemoteConfig 1.3.3 | ThinkingAnalyticsSDK 3.6.5 |
| iOS 12 及以上 | TDExperiment 1.0.3 | TDRemoteConfig 1.3.4 | ThinkingSDK 3.6.3 |

## 本地接入

插件使用 Dart 空安全，需要 Dart 2.12 及以上。`td_experiment` 直接依赖 `td_remote_config 1.1.0`，由它引入 `thinking_analytics 3.4.0`。示例应用直接调用采集接口，因此也声明采集插件。应用与本仓库同级时，在应用的 `pubspec.yaml` 中添加以下依赖，然后运行 `flutter pub get`。

```yaml
dependencies:
  thinking_analytics: ^3.4.0
  td_experiment:
    path: ../tdexperiment-flutter
```

Android 工程需要启用 `mavenCentral()`。iOS 支持 Swift Package Manager 和 CocoaPods。使用 SwiftPM 时，在应用的 Other Linker Flags 中保留 `$(inherited) -ObjC`。使用 CocoaPods 时，在 `ios/Podfile` 顶部添加以下源，保留项目已有的其他源，然后执行 `pod install --repo-update`。

```ruby
source 'https://github.com/ThinkingDataAnalytics/ThinkingDataSpecs.git'
source 'https://cdn.cocoapods.org/'
```

Android 和 iOS 的实验插件只直接声明对应平台的原生实验 SDK。仅使用实验功能时，无需手动初始化 `TDRemoteConfig`。iOS 请统一依赖管理方式，避免重复链接原生库。联调同级源码时请参考[示例的本地覆盖配置](example/README.md)。

## 初始化与首次拉取

在满足隐私授权要求后，先初始化默认采集实例，再用相同的 App ID 和 Server URL 启动实验。已有采集实例时请跳过 `TDAnalytics.init`。每次应用启动只需初始化一次。

`init` 和 `initWithConfig` 都返回 `Future<void>`，首次拉取并解析成功后完成。需要使用首次拉取结果时，先 `await` 再读取参数。无需自定义参数时，可以将下方的实验初始化调用替换为 `await TDExperiment.init(appId, serverUrl);`。

```dart
import 'package:flutter/services.dart';
import 'package:td_experiment/td_experiment.dart';
import 'package:thinking_analytics/td_analytics.dart';

Future<String> initializeAndLoadBanner(String appId, String serverUrl) async {
  TDAnalytics.init(appId, serverUrl);
  try {
    await TDExperiment.initWithConfig(TDExperimentSettings(
      appId: appId,
      serverUrl: serverUrl,
      customBucketId: {'account': 'test-user'},
      customFetchParams: {'level': 5},
    ));
  } on PlatformException catch (e) {
    if (e.code != 'fetch_failed' && e.code != 'timeout') rethrow;
    // 首次拉取失败或超时，继续读取缓存或使用业务默认值。
  }
  return TDExperiment.getValueAsString('banner', defaultValue: 'control');
}
```

如果首屏无需等待实验结果，可以选择下面的写法。请为返回的 Future 添加错误处理。首次拉取完成前读取参数可能得到缓存值或默认值。

```dart
void initializeInBackground(String appId, String serverUrl) {
  TDAnalytics.init(appId, serverUrl);
  TDExperiment.init(appId, serverUrl).catchError((Object error) {
    print('实验初始化失败 · $error');
  });
}
```

- 空 App ID 或无效的 HTTP/HTTPS 地址会使初始化 Future 以 `ArgumentError` 结束。
- 在同一个 Dart isolate 中，`init` 和 `initWithConfig` 按 App ID 共享初始化状态。首次拉取期间的重复调用返回同一个 Future。拉取结束后，即使首拉失败或超时，重复初始化也会直接完成，不会再次拉取。需要重试时请调用 `fetch()`。
- 同一 App ID 以首次启动的配置为准。更换服务地址会返回 `StateError`。如需更新分桶 ID 或请求参数，请使用下方的更新接口。
- 初次拉取和主动拉取失败时，`PlatformException.code` 为 `fetch_failed`，`details` 保留原生错误码。30 秒内没有收到原生回调时，`code` 为 `timeout`，后台请求可能继续。稍后调用 `fetch()` 重试即可。

## 更新参数和读取实验

`enableLog`、`setCustomBucketId`、`setCustomFetchParams` 和 `exposure` 均返回 `void`，调用时请移除 `await`。分桶 ID 的键和值都必须是字符串，请求参数必须能编码为 JSON 对象。首次拉取结束后，可以更新参数并等待 `fetch()` 完成，再读取新值。各读取方法均支持传入同类型的 `defaultValue`。

```dart
TDExperiment.setCustomBucketId({'account': 'another-user'});
TDExperiment.setCustomFetchParams({'level': 8});
await TDExperiment.fetch();

final title = await TDExperiment.getValueAsString('title', defaultValue: '首页');
final price = await TDExperiment.getValueAsDouble('price', defaultValue: 9.9);
final enabled = await TDExperiment.getValueAsBoolean('enabled');
final layout = await TDExperiment.getValueAsJson('layout');
```

默认开启自动曝光，读取命中实验的参数时由原生 SDK 处理曝光。需要预加载参数并在实际展示时曝光，请在初始化时设置 `automaticExposureTracking: false`，展示后调用 `TDExperiment.exposure('banner')`。

## 调试

- `TDExperiment.enableLog(true)` 开启实验日志。
- `TDExperiment.getSDKVersion()` 返回 Flutter 插件版本，`await TDExperiment.getNativeSDKVersion()` 返回当前平台的原生实验 SDK 版本。
- 在 [example](example/README.md) 中输入测试项目参数即可联调。分别在插件根目录和 `example/` 运行 `flutter test` 可验证平台通道和页面交互。
