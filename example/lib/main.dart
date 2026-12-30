import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:td_experiment/td_experiment.dart';
import 'package:thinking_analytics/td_analytics.dart';

void main() => runApp(const ExperimentExample());

class ExperimentExample extends StatelessWidget {
  const ExperimentExample({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'TDExperiment',
        theme: ThemeData(
          colorSchemeSeed: const Color(0xff2558cb),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        home: const ExperimentPage(),
      );
}

class ExperimentPage extends StatefulWidget {
  const ExperimentPage({super.key});

  @override
  State<ExperimentPage> createState() => _ExperimentPageState();
}

enum ValueType { string, number, boolean, json }

class _ExperimentPageState extends State<ExperimentPage> {
  String appId = const String.fromEnvironment('TD_APP_ID');
  String server = const String.fromEnvironment('TD_SERVER_URL');
  String key = const String.fromEnvironment('TD_FEATURE_KEY');
  String buckets = '{}';
  String params = '{}';
  ValueType type = ValueType.string;
  bool automatic = true;
  bool analyticsStarted = false;
  bool started = false;
  bool busy = false;
  String? nativeVersion;
  String status = '请输入测试项目参数。示例会先初始化采集 SDK，再启动实验并拉取参数。';

  Future<void> run(Future<String> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    String message;
    try {
      message = await action();
    } on PlatformException catch (e) {
      message = [e.code, e.details, e.message].whereType<Object>().join(' · ');
    } catch (error) {
      message = error.toString();
    }
    if (mounted) {
      setState(() {
        busy = false;
        status = message;
      });
    }
  }

  Map<String, dynamic> parse(String value) {
    final result = jsonDecode(value);
    if (result is! Map<String, dynamic>) {
      throw const FormatException('请输入 JSON 对象');
    }
    return result;
  }

  Future<String> start() async {
    final id = appId.trim();
    final url = server.trim();
    final uri = Uri.tryParse(url);
    if (id.isEmpty ||
        uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw const FormatException('请输入 App ID 和有效的 HTTP 或 HTTPS 地址');
    }
    final settings = TDExperimentSettings(
      appId: id,
      serverUrl: url,
      automaticExposureTracking: automatic,
      customBucketId: Map<String, String>.from(parse(buckets)),
      customFetchParams: parse(params),
    );
    if (!analyticsStarted) {
      TDAnalytics.init(id, url);
      analyticsStarted = true;
    }
    try {
      await TDExperiment.initWithConfig(settings);
    } on PlatformException catch (error) {
      // 启动后的首次网络失败不影响后续的缓存读取和重试。
      started = error.code == 'fetch_failed' || error.code == 'timeout';
      rethrow;
    }
    started = true;
    if (mounted) showNativeVersion();
    return '首次拉取成功';
  }

  Future<void> showNativeVersion() async {
    try {
      final version = await TDExperiment.getNativeSDKVersion();
      if (mounted) setState(() => nativeVersion = version);
    } on Exception catch (error) {
      debugPrint('无法读取原生 SDK 版本 · $error');
    }
  }

  Future<String> fetch() async {
    final ids = Map<String, String>.from(parse(buckets));
    final values = parse(params);
    TDExperiment.setCustomBucketId(ids);
    TDExperiment.setCustomFetchParams(values);
    await TDExperiment.fetch();
    return '已按最新参数重新拉取';
  }

  Future<String> read() async {
    final feature = key.trim();
    final value = switch (type) {
      ValueType.string =>
        await TDExperiment.getValueAsString(feature, defaultValue: 'control'),
      ValueType.number => await TDExperiment.getValueAsDouble(feature),
      ValueType.boolean => await TDExperiment.getValueAsBoolean(feature),
      ValueType.json => await TDExperiment.getValueAsJson(feature),
    };
    return '$feature = ${jsonEncode(value)}';
  }

  Widget field(String label, String initial, ValueChanged<String> change,
          {bool fixed = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          initialValue: initial,
          enabled: !busy && !(analyticsStarted && fixed),
          decoration: InputDecoration(labelText: label),
          onChanged: change,
          autocorrect: false,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar:
          AppBar(title: Text('TDExperiment · ${TDExperiment.getSDKVersion()}')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field('App ID', appId, (v) => appId = v, fixed: true),
              field('Server URL', server, (v) => server = v, fixed: true),
              field('分桶 ID · JSON 字符串映射', buckets, (v) => buckets = v),
              field('请求参数 · JSON 对象', params, (v) => params = v),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('读取时自动曝光'),
                value: automatic,
                onChanged: busy || started
                    ? null
                    : (v) => setState(() => automatic = v),
              ),
              FilledButton(
                onPressed: busy ? null : () => run(started ? fetch : start),
                child: Text(started ? '更新参数并重新拉取' : '初始化并拉取'),
              ),
              const SizedBox(height: 20),
              field('实验参数 Key', key, (v) => key = v),
              SegmentedButton<ValueType>(
                segments: const [
                  ButtonSegment(value: ValueType.string, label: Text('字符串')),
                  ButtonSegment(value: ValueType.number, label: Text('数值')),
                  ButtonSegment(value: ValueType.boolean, label: Text('布尔')),
                  ButtonSegment(value: ValueType.json, label: Text('JSON')),
                ],
                showSelectedIcon: false,
                selected: {type},
                onSelectionChanged:
                    busy ? null : (v) => setState(() => type = v.single),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: FilledButton.tonal(
                  onPressed: !started || busy ? null : () => run(read),
                  child: const Text('读取参数'),
                )),
                const SizedBox(width: 12),
                Expanded(
                    child: OutlinedButton(
                  onPressed: !started || busy || automatic
                      ? null
                      : () => run(() async {
                            TDExperiment.exposure(key.trim());
                            return '已调用手动曝光接口';
                          }),
                  child: const Text('手动曝光'),
                )),
              ]),
              const SizedBox(height: 16),
              if (busy) const LinearProgressIndicator(),
              if (nativeVersion != null) Text('原生 SDK $nativeVersion'),
              ColoredBox(
                color: theme.colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(busy ? '等待 SDK 返回…' : status),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
