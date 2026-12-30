package cn.thinkingdata.td_experiment;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;

import cn.thinkingdata.experiment.TDCallback;
import cn.thinkingdata.experiment.TDExperiment;
import cn.thinkingdata.experiment.TDExperimentConfig;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.JSONMethodCodec;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public final class TDExperimentPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private Context context;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(),
                "thinkingdata.cn/Experiment", JSONMethodCodec.INSTANCE);
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
        context = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        JSONObject args = call.arguments instanceof JSONObject
                ? (JSONObject) call.arguments : new JSONObject();
        try {
            switch (call.method) {
                case "getSDKVersion":
                    result.success(TDExperiment.getSDKVersion());
                    return;
                case "enableLog":
                    TDExperiment.enableLog(args.getBoolean("enable"));
                    break;
                case "initWithConfig":
                    TDExperimentConfig config = new TDExperimentConfig(
                            args.getString("appId"), args.getString("serverUrl"));
                    config.automaticExposureTracking = args.getBoolean("automaticExposureTracking");
                    config.customFetchParams = args.optJSONObject("customFetchParams");
                    if (args.has("customBucketId")) {
                        config.customBucketId = bucketIds(args.getJSONObject("customBucketId"));
                    }
                    startFetch(config, result);
                    return;
                case "fetch":
                    startFetch(null, result);
                    return;
                case "setCustomFetchParams":
                    TDExperiment.setCustomFetchParams(args);
                    break;
                case "setCustomBucketId":
                    TDExperiment.setCustomBucketId(bucketIds(args));
                    break;
                case "getValueAsString":
                    result.success(TDExperiment.getValueAsString(
                            args.getString("key"), args.getString("defaultValue")));
                    return;
                case "getValueAsDouble":
                    double fallback = args.getDouble("defaultValue");
                    double value = TDExperiment.getValueAsDouble(args.getString("key"), fallback);
                    // Native string conversion also accepts NaN and Infinity, which JSON cannot encode.
                    result.success(Double.isNaN(value) || Double.isInfinite(value) ? fallback : value);
                    return;
                case "getValueAsBoolean":
                    result.success(TDExperiment.getValueAsBoolean(
                            args.getString("key"), args.getBoolean("defaultValue")));
                    return;
                case "getValueAsJson":
                    result.success(TDExperiment.getValueAsJson(
                            args.getString("key"), args.getJSONObject("defaultValue")));
                    return;
                case "exposure":
                    TDExperiment.exposure(args.getString("key"));
                    break;
                default:
                    result.notImplemented();
                    return;
            }
            result.success(null);
        } catch (JSONException | IllegalArgumentException e) {
            result.error("invalid_argument", e.getMessage(), null);
        } catch (RuntimeException e) {
            result.error("native_error", e.getMessage(), null);
        }
    }

    private static Map<String, String> bucketIds(JSONObject ids) throws JSONException {
        Map<String, String> result = new HashMap<>();
        Iterator<String> keys = ids.keys();
        while (keys.hasNext()) {
            String key = keys.next();
            result.put(key, ids.getString(key));
        }
        return result;
    }

    private void startFetch(TDExperimentConfig config, MethodChannel.Result result) {
        FetchReply reply = new FetchReply(result);
        try {
            if (config != null) {
                config.initCallback = reply;
                TDExperiment.init(context, config);
            } else {
                TDExperiment.fetch().addOnSuccessListener(reply::onFetchSuccess)
                        .addOnFailureListener(reply::onError);
            }
        } catch (RuntimeException e) {
            reply.finish("native_error", e.getMessage(), null);
        }
    }

    // The native SDK can retain the startup callback and retry after reconnection.
    // Release the Flutter reply after one completion, including when offline.
    private static final class FetchReply implements TDCallback {
        private final Handler main = new Handler(Looper.getMainLooper());
        private final Runnable timeout = () -> finish("timeout", "Experiment fetch timed out", null);
        private MethodChannel.Result pending;

        FetchReply(MethodChannel.Result result) {
            pending = result;
            main.postDelayed(timeout, 30000);
        }

        @Override
        public void onFetchSuccess() {
            main.post(() -> finish(null, null, null));
        }

        @Override
        public void onError(int code, String message) {
            main.post(() -> finish("fetch_failed", message, code));
        }

        void finish(String error, String message, Integer code) {
            MethodChannel.Result result = pending;
            if (result == null) return;
            pending = null;
            main.removeCallbacks(timeout);
            if (error == null) {
                result.success(null);
            } else {
                result.error(error, message, code);
            }
        }
    }
}
