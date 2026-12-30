import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:td_experiment_example/main.dart';

void main() {
  const channel =
      MethodChannel('thinkingdata.cn/Experiment', JSONMethodCodec());
  const analytics = MethodChannel('thinkingdata.cn/ThinkingAnalytics');

  testWidgets('page waits for the initial fetch before enabling retry',
      (tester) async {
    final pending = Completer<void>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(analytics, (_) async => 0);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'initWithConfig') {
        await pending.future;
        return null;
      }
      if (call.method == 'getSDKVersion') return '1.0.3';
      fail('Unexpected call ${call.method}');
    });
    await tester.pumpWidget(const ExperimentExample());
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'success-project');
    await tester.enterText(fields.at(1), 'https://example.test');
    final start = find.text('初始化并拉取');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pump();
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '初始化并拉取'))
            .onPressed,
        isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('更新参数并重新拉取'), findsOneWidget);
    expect(find.text('原生 SDK 1.0.3'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data,
        '首次拉取成功');
  });

  testWidgets(
      'retry after a failed first fetch keeps cached reads and manual exposure available',
      (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(analytics,
        (call) async {
      calls.add(call);
      return 0;
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call);
      if (call.method == 'initWithConfig') {
        throw PlatformException(
            code: 'fetch_failed', message: 'offline', details: -12);
      }
      if (call.method == 'getValueAsString') return 'cached';
      return null;
    });
    await tester.pumpWidget(const ExperimentExample());
    expect(calls, isEmpty);

    Future<void> tap(String label) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), ' project ');
    await tester.enterText(fields.at(1), 'invalid');
    await tap('初始化并拉取');
    expect(calls, isEmpty);
    await tester.enterText(fields.at(1), ' https://example.test ');
    await tap('读取时自动曝光');
    await tap('初始化并拉取');
    expect(calls.map((call) => call.method), ['getInstance', 'initWithConfig']);
    for (final call in calls) {
      expect(call.arguments['appId'], 'project');
      expect(call.arguments['serverUrl'], 'https://example.test');
    }
    expect(calls.last.arguments['automaticExposureTracking'], isFalse);
    String status() =>
        tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(status(), contains('offline'));

    await tester.enterText(fields.at(4), 'banner');
    await tap('读取参数');
    expect(status(), 'banner = "cached"');
    await tap('手动曝光');
    expect(calls.last.arguments, {'key': 'banner'});
    await tester.enterText(fields.at(3), '{"level":4}');
    await tap('更新参数并重新拉取');
    expect(calls.map((c) => c.method), [
      'getInstance',
      'initWithConfig',
      'getValueAsString',
      'exposure',
      'setCustomBucketId',
      'setCustomFetchParams',
      'fetch',
    ]);
    expect(calls[5].arguments, {'level': 4});
    expect(status(), '已按最新参数重新拉取');
  });
}
