import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:td_experiment/td_experiment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel =
      MethodChannel('thinkingdata.cn/Experiment', JSONMethodCodec());
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late Future<dynamic> Function(MethodCall) handle;

  setUp(() {
    calls.clear();
    handle = (call) async => null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return handle(call);
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('simple init sends only the experiment options with auto exposure',
      () async {
    await TDExperiment.init(' project ', ' https://example.test ');
    await TDExperiment.init('project', 'https://example.test');
    expect(calls.single.method, 'initWithConfig');
    expect(calls.single.arguments, {
      'appId': 'project',
      'serverUrl': 'https://example.test',
      'automaticExposureTracking': true,
    });
  });

  test('concurrent init calls share one native request and future', () async {
    final pending = Completer<void>();
    handle = (_) => pending.future;
    final first = TDExperiment.init(' concurrent ', 'https://example.test');
    final second = TDExperiment.initWithConfig(TDExperimentSettings(
      appId: 'concurrent',
      serverUrl: ' https://example.test ',
    ));
    expect(second, same(first));
    pending.complete();
    await Future.wait([first, second]);
    await TDExperiment.init('concurrent', 'https://example.test');
    await TDExperiment.fetch();
    expect(calls.map((c) => c.method), ['initWithConfig', 'fetch']);
  });

  test('concurrent callers share the initial fetch failure', () async {
    final pending = Completer<void>();
    handle = (_) => pending.future;
    final first = TDExperiment.init('offline', 'https://example.test');
    final second = TDExperiment.init('offline', 'https://example.test');
    expect(second, same(first));
    final failure = throwsA(isA<PlatformException>()
        .having((e) => e.code, 'code', 'fetch_failed')
        .having((e) => e.details, 'details', -12));
    final checks = [
      expectLater(first, failure),
      expectLater(second, failure),
    ];
    pending
        .completeError(PlatformException(code: 'fetch_failed', details: -12));
    await Future.wait(checks);
    expect(calls, hasLength(1));
  });

  test('a different project is independent and a URL change fails fast',
      () async {
    await TDExperiment.init('app-a', 'https://example.test');
    await expectLater(
        TDExperiment.init('app-a', 'https://other.test'), throwsStateError);
    await TDExperiment.init('app-b', 'https://example.test');
    expect(calls.map((c) => c.arguments['appId']), ['app-a', 'app-b']);
  });

  test('a rejected startup can be corrected and retried', () async {
    handle = (_) async => throw PlatformException(code: 'invalid_argument');
    await expectLater(TDExperiment.init('retry', 'https://example.test'),
        throwsA(isA<PlatformException>()));
    handle = (_) async => null;
    await TDExperiment.init('retry', 'https://example.test');
    expect(calls.map((c) => c.method), ['initWithConfig', 'initWithConfig']);
  });

  test('startup waits for the initial fetch and snapshots nested options',
      () async {
    final firstFetch = Completer<void>();
    handle = (_) => firstFetch.future;
    final params = <String, dynamic>{
      'level': 7,
      'tags': ['one', null, true]
    };
    var finished = false;
    final startup = TDExperiment.initWithConfig(TDExperimentSettings(
      appId: 'nested',
      serverUrl: 'https://example.test',
      automaticExposureTracking: false,
      customBucketId: {'group': '用户一'},
      customFetchParams: params,
    )).then((_) => finished = true);
    params['level'] = 9;
    await Future<void>.delayed(Duration.zero);
    expect(finished, isFalse);
    final args = calls.single.arguments;
    expect(args['automaticExposureTracking'], false);
    expect(args['customBucketId'], {'group': '用户一'});
    expect(args['customFetchParams'], {
      'level': 7,
      'tags': ['one', null, true]
    });
    firstFetch.complete();
    await startup;
    expect(finished, isTrue);
    await TDExperiment.init('nested', 'https://example.test');
    expect(calls, hasLength(1));
  });

  test('empty identifiers and invalid URLs never reach the native SDK',
      () async {
    await expectLater(
        TDExperiment.init(' ', 'https://example.test'), throwsArgumentError);
    for (final url in ['', 'not a URL', 'https://', 'file:///tmp/data']) {
      await expectLater(TDExperiment.init('id', url), throwsArgumentError);
    }
    await expectLater(
        TDExperiment.getValueAsBoolean('  '), throwsArgumentError);
    expect(() => TDExperiment.exposure(''), throwsArgumentError);
    expect(calls, isEmpty);
  });

  test('rejects defaults that cannot be encoded as JSON numbers', () async {
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity
    ]) {
      await expectLater(TDExperiment.getValueAsDouble('n', defaultValue: value),
          throwsArgumentError);
    }
    expect(calls, isEmpty);
  });

  test('forwards logging, params, bucket and exposure without extra fetches',
      () async {
    TDExperiment.enableLog(false);
    TDExperiment.setCustomFetchParams({'level': 3, 'vip': true});
    TDExperiment.setCustomBucketId({'device': 'A'});
    await TDExperiment.fetch();
    TDExperiment.exposure('home');
    await Future<void>.delayed(Duration.zero);
    expect(calls.map((c) => c.method), [
      'enableLog',
      'setCustomFetchParams',
      'setCustomBucketId',
      'fetch',
      'exposure'
    ]);
    expect(calls.first.arguments, {'enable': false});
    expect(calls[1].arguments, {'level': 3, 'vip': true});
    expect(calls[2].arguments, {'device': 'A'});
    expect(calls.last.arguments, {'key': 'home'});
  });

  test('typed native values include integer JSON numbers and nested maps',
      () async {
    final document = {
      'nested': {
        'list': [null, false, '中文']
      }
    };
    handle = (call) async => {
          'getValueAsString': '',
          'getValueAsDouble': 2,
          'getValueAsBoolean': false,
          'getValueAsJson': document,
        }[call.method];
    expect(
        await TDExperiment.getValueAsString('a', defaultValue: 'fallback'), '');
    expect(await TDExperiment.getValueAsDouble('b', defaultValue: 1.5), 2.0);
    expect(
        await TDExperiment.getValueAsBoolean('c', defaultValue: true), false);
    final json = await TDExperiment.getValueAsJson('d', defaultValue: {'a': 1});
    expect(json, document);
    expect(json['nested'], isA<Map<String, dynamic>>());
    expect(calls.map((c) => c.arguments['key']), ['a', 'b', 'c', 'd']);
    expect(calls.map((c) => c.arguments['defaultValue']), [
      'fallback',
      1.5,
      true,
      {'a': 1}
    ]);
  });

  test('missing values use the caller or SDK defaults', () async {
    expect(await TDExperiment.getValueAsString('a'), '');
    expect(await TDExperiment.getValueAsBoolean('b'), false);
    expect(await TDExperiment.getValueAsDouble('n'), 0.0);
    expect(await TDExperiment.getValueAsJson('doc'), isEmpty);
    expect(
        await TDExperiment.getValueAsJson('doc',
            defaultValue: {'variant': 'A'}),
        {'variant': 'A'});
  });

  test(
      'startup failure preserves the native error and allows cached read and retry',
      () async {
    handle = (call) async {
      if (call.method == 'initWithConfig') {
        throw PlatformException(
            code: 'fetch_failed', message: 'offline', details: -12);
      }
      if (call.method == 'getValueAsString') return 'cached';
      return null;
    };
    await expectLater(
        TDExperiment.init('id', 'https://example.test'),
        throwsA(isA<PlatformException>()
            .having((e) => e.code, 'code', 'fetch_failed')
            .having((e) => e.details, 'details', -12)
            .having((e) => e.message, 'message', 'offline')));
    expect(await TDExperiment.getValueAsString('key'), 'cached');
    await TDExperiment.fetch();
    await TDExperiment.init('id', 'https://example.test');
    expect(calls.map((c) => c.method),
        ['initWithConfig', 'getValueAsString', 'fetch']);
  });

  test('initial and manual fetch futures both propagate timeout', () async {
    handle = (_) async => throw PlatformException(code: 'timeout');
    final timeout = throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'timeout'));
    await expectLater(
        TDExperiment.initWithConfig(TDExperimentSettings(
          appId: 'timeout-project',
          serverUrl: 'https://example.test',
        )),
        timeout);
    await expectLater(TDExperiment.fetch(), timeout);
    await TDExperiment.init('timeout-project', 'https://example.test');
    expect(calls.map((c) => c.method), ['initWithConfig', 'fetch']);
  });

  test('void methods handle channel failures without an error callback',
      () async {
    handle = (_) async => throw PlatformException(code: 'native_error');
    TDExperiment.enableLog(true);
    TDExperiment.setCustomBucketId({'account': '1'});
    TDExperiment.setCustomFetchParams({'level': 1});
    TDExperiment.exposure('home');
    await Future<void>.delayed(Duration.zero);
    expect(calls, hasLength(4));
  });

  test('overlapping fetch replies are matched to their own future', () async {
    final pending = [Completer<void>(), Completer<void>()];
    handle = (_) => pending[calls.length - 1].future;
    final first = TDExperiment.fetch();
    final second = TDExperiment.fetch();
    pending[1].complete();
    await second;
    final verify = expectLater(
        first,
        throwsA(
            isA<PlatformException>().having((e) => e.code, 'code', 'timeout')));
    pending[0].completeError(PlatformException(code: 'timeout'));
    await verify;
    expect(calls, hasLength(2));
  });

  test('Flutter and native SDK versions are distinct', () async {
    handle = (_) async => '1.0.3';
    expect(TDExperiment.getSDKVersion(), '1.0.0');
    expect(await TDExperiment.getNativeSDKVersion(), '1.0.3');
    expect(calls.single.method, 'getSDKVersion');
  });
}
