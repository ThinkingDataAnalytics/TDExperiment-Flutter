import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

/// Startup options for the native experiment instance.
class TDExperimentSettings {
  TDExperimentSettings({
    this.appId = '',
    this.serverUrl = '',
    this.automaticExposureTracking = true,
    this.customBucketId,
    this.customFetchParams,
  });

  String appId;
  String serverUrl;
  bool automaticExposureTracking;
  Map<String, String>? customBucketId;
  Map<String, dynamic>? customFetchParams;
}

class _Startup {
  _Startup(this.serverUrl);

  final String serverUrl;
  Future<void>? pending;
}

/// Initialize the default TDAnalytics instance first, then start experiments
/// with the same app ID and server URL. The native SDK manages caching and exposure.
class TDExperiment {
  TDExperiment._();

  static const _channel =
      MethodChannel('thinkingdata.cn/Experiment', JSONMethodCodec());
  // Native SDKs only start the experiment template once per app ID.
  static final _startups = <String, _Startup>{};

  /// Version of this Flutter package.
  static String getSDKVersion() => '1.0.0';

  /// Version of the native SDK linked into the current app.
  static Future<String> getNativeSDKVersion() async =>
      (await _invoke<String>('getSDKVersion'))!;

  static void enableLog(bool enable) => _send('enableLog', {'enable': enable});

  /// Starts the SDK and completes when the first fetch finishes.
  static Future<void> init(String appId, String serverUrl) =>
      initWithConfig(TDExperimentSettings(appId: appId, serverUrl: serverUrl));

  /// The first configuration wins for each app ID. Concurrent callers share
  /// the initial fetch. After startup, repeat calls complete without fetching.
  /// Use [fetch] to retry a failed or timed-out initial fetch.
  static Future<void> initWithConfig(TDExperimentSettings settings) {
    final appId = settings.appId.trim();
    final url = settings.serverUrl.trim();
    if (appId.isEmpty) {
      return Future<void>.error(ArgumentError('appId must not be empty'));
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const ['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      return Future<void>.error(
          ArgumentError('serverUrl must be an HTTP or HTTPS URL'));
    }
    final existing = _startups[appId];
    if (existing != null) {
      if (existing.serverUrl != url) {
        return Future<void>.error(
            StateError('Cannot change serverUrl for an existing appId'));
      }
      return existing.pending ?? Future<void>.value();
    }

    final startup = _Startup(url);
    _startups[appId] = startup;
    final pending = _start(appId, startup, settings);
    startup.pending = pending;
    return pending;
  }

  static Future<void> _start(
      String appId, _Startup startup, TDExperimentSettings settings) async {
    try {
      await _invoke<void>('initWithConfig', {
        'appId': appId,
        'serverUrl': startup.serverUrl,
        'automaticExposureTracking': settings.automaticExposureTracking,
        if (settings.customBucketId != null)
          'customBucketId': settings.customBucketId,
        if (settings.customFetchParams != null)
          'customFetchParams': settings.customFetchParams,
      });
    } catch (error) {
      // Fetch errors happen after native startup. Only retry startup itself
      // when the configuration or platform call was rejected.
      if (error is! PlatformException ||
          (error.code != 'fetch_failed' && error.code != 'timeout')) {
        _startups.remove(appId);
      }
      rethrow;
    } finally {
      startup.pending = null;
    }
  }

  static void setCustomFetchParams(Map<String, dynamic> params) =>
      _send('setCustomFetchParams', params);

  static void setCustomBucketId(Map<String, String> bucketId) =>
      _send('setCustomBucketId', bucketId);

  /// Completes after the native SDK has parsed the experiment configuration.
  static Future<void> fetch() => _invoke<void>('fetch');

  static Future<String> getValueAsString(String key,
          {String defaultValue = ''}) =>
      _read('getValueAsString', key, defaultValue);

  static Future<double> getValueAsDouble(String key,
      {double defaultValue = 0}) async {
    if (!defaultValue.isFinite) {
      throw ArgumentError.value(defaultValue, 'defaultValue', 'Must be finite');
    }
    return (await _read<num>('getValueAsDouble', key, defaultValue)).toDouble();
  }

  static Future<bool> getValueAsBoolean(String key,
          {bool defaultValue = false}) =>
      _read('getValueAsBoolean', key, defaultValue);

  static Future<Map<String, dynamic>> getValueAsJson(String key,
          {Map<String, dynamic> defaultValue = const {}}) =>
      _read('getValueAsJson', key, defaultValue);

  /// Manually records an exposure when the feature is actually shown.
  static void exposure(String featureKey) =>
      _send('exposure', {'key': _key(featureKey)});

  static String _key(String key) {
    if (key.trim().isEmpty) {
      throw ArgumentError('Feature key must not be empty');
    }
    return key;
  }

  static Future<T> _read<T>(String method, String key, T fallback) async {
    final value =
        await _invoke<T>(method, {'key': _key(key), 'defaultValue': fallback});
    return value ?? fallback;
  }

  // Fire-and-forget commands have no caller waiting for a platform reply.
  static void _send(String method, Map<String, dynamic> args) {
    _invoke<void>(method, args).catchError((Object error) {
      if (kDebugMode) {
        final code = error is PlatformException ? error.code : 'channel_error';
        debugPrint('TDExperiment.$method failed ($code)');
      }
    });
  }

  static Future<T?> _invoke<T>(String method, [Map<String, dynamic>? args]) {
    WidgetsFlutterBinding.ensureInitialized();
    return _channel.invokeMethod<T>(method, args);
  }
}
