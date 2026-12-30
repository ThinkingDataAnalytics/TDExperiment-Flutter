#import "include/td_experiment/TDExperimentPlugin.h"
#import <TDExperiment/TDExperiment.h>
#import <math.h>

@implementation TDExperimentPlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    FlutterMethodChannel *channel = [FlutterMethodChannel
        methodChannelWithName:@"thinkingdata.cn/Experiment"
              binaryMessenger:registrar.messenger
                        codec:FlutterJSONMethodCodec.sharedInstance];
    [registrar addMethodCallDelegate:[self new] channel:channel];
}

// Startup tasks can survive a network failure. Only the first result belongs
// to this call. Clear the captured reply even if the SDK keeps the task.
static void TDObserveFetch(TDExperimentTask *task, FlutterResult result) {
    __block FlutterResult pending = [result copy];
    void (^finish)(FlutterError *) = ^(FlutterError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!pending) return;
            FlutterResult reply = pending;
            pending = nil;
            reply(error);
        });
    };
    [task addOnSuccessListener:^{ finish(nil); }];
    [task addOnFailureListener:^(NSInteger code, NSString *message) {
        finish([FlutterError errorWithCode:@"fetch_failed" message:message details:@(code)]);
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{
        if (pending) finish([FlutterError errorWithCode:@"timeout"
                                               message:@"Experiment fetch timed out" details:nil]);
    });
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
    NSString *method = call.method;
    NSDictionary *args = call.arguments;
    if ([method isEqualToString:@"getSDKVersion"]) {
        result([TDExperiment getSDKVersion]);
        return;
    } else if ([method isEqualToString:@"enableLog"]) {
        [TDExperiment enableLog:[args[@"enable"] boolValue]];
    } else if ([method isEqualToString:@"initWithConfig"]) {
        NSString *appId = args[@"appId"];
        NSString *url = args[@"serverUrl"];
        if (!appId.length || !url.length || ![NSURL URLWithString:url]) {
            result([FlutterError errorWithCode:@"invalid_argument"
                                       message:@"Invalid appId or serverUrl" details:nil]);
            return;
        }
        TDExperimentConfig *config = [[TDExperimentConfig alloc] initWithAppId:appId serverUrl:url];
        config.automaticExposureTracking = [args[@"automaticExposureTracking"] boolValue];
        config.customBucketId = args[@"customBucketId"];
        config.customFetchParams = args[@"customFetchParams"];
        config.startupTask = [TDExperimentTask new];
        TDObserveFetch(config.startupTask, result);
        [TDExperiment startWithConfig:config];
        return;
    } else if ([method isEqualToString:@"fetch"]) {
        TDObserveFetch([TDExperiment fetch], result);
        return;
    } else if ([method isEqualToString:@"setCustomFetchParams"]) {
        [TDExperiment setCustomFetchParams:args];
    } else if ([method isEqualToString:@"setCustomBucketId"]) {
        [TDExperiment setCustomBucketId:args];
    } else if ([method isEqualToString:@"getValueAsString"]) {
        result([TDExperiment getValueAsString:args[@"key"] defaultValue:args[@"defaultValue"]]);
        return;
    } else if ([method isEqualToString:@"getValueAsDouble"]) {
        NSNumber *value = [TDExperiment getValueAsNumber:args[@"key"] defaultValue:args[@"defaultValue"]];
        // Keep NSDecimalNumber intact so the JSON codec preserves its decimal digits.
        result(value && isfinite(value.doubleValue) ? value : args[@"defaultValue"]);
        return;
    } else if ([method isEqualToString:@"getValueAsBoolean"]) {
        result(@([TDExperiment getValueAsBoolean:args[@"key"] defaultValue:[args[@"defaultValue"] boolValue]]));
        return;
    } else if ([method isEqualToString:@"getValueAsJson"]) {
        result([TDExperiment getValueAsJson:args[@"key"] defaultValue:args[@"defaultValue"]]);
        return;
    } else if ([method isEqualToString:@"exposure"]) {
        [TDExperiment exposure:args[@"key"]];
    } else {
        result(FlutterMethodNotImplemented);
        return;
    }
    result(nil);
}

@end
