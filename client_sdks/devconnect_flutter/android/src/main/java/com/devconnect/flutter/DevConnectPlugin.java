package com.devconnect.flutter;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.provider.Settings;
import android.view.WindowManager;

import androidx.annotation.NonNull;
import androidx.annotation.RequiresApi;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * DevConnect's Android side: a device id, whether the window is secure, and
 * the crashes Android recorded for this app. It does nothing until the Dart
 * side asks, which only happens while DevConnect runs.
 */
public class DevConnectPlugin
    implements FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
  /** A trace longer than this is cut. */
  private static final int MAX_TRACE = 256 * 1024;

  private MethodChannel channel;
  private Context context;
  private Activity activity;

  @Override
  public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    context = binding.getApplicationContext();
    channel = new MethodChannel(binding.getBinaryMessenger(), "devconnect_manage_kit");
    channel.setMethodCallHandler(this);
  }

  @Override
  public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    channel.setMethodCallHandler(null);
  }

  @Override
  public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
    activity = binding.getActivity();
  }

  @Override
  public void onDetachedFromActivityForConfigChanges() {
    activity = null;
  }

  @Override
  public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
    activity = binding.getActivity();
  }

  @Override
  public void onDetachedFromActivity() {
    activity = null;
  }

  @Override
  public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
    switch (call.method) {
      case "deviceId":
        // ANDROID_ID is per signing key and user: two emulators differ.
        result.success(
            Settings.Secure.getString(context.getContentResolver(), Settings.Secure.ANDROID_ID)
                + ":" + context.getPackageName());
        break;
      case "isSecure":
        result.success(activity != null
            && (activity.getWindow().getAttributes().flags
                & WindowManager.LayoutParams.FLAG_SECURE) != 0);
        break;
      case "crashes":
        result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
            ? crashes() : new ArrayList<Map<String, Object>>());
        break;
      default:
        result.notImplemented();
    }
  }

  /**
   * Exits by crash, native crash or ANR since the last call, oldest first, as
   * client:crash payloads.
   */
  @RequiresApi(Build.VERSION_CODES.R)
  private List<Map<String, Object>> crashes() {
    ActivityManager manager = (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
    SharedPreferences prefs =
        context.getSharedPreferences("devconnect_manage_kit", Context.MODE_PRIVATE);
    long reported = prefs.getLong("lastExitTimestamp", 0);
    long newest = reported;
    List<Map<String, Object>> found = new ArrayList<>();
    for (ApplicationExitInfo exit :
        manager.getHistoricalProcessExitReasons(context.getPackageName(), 0, 16)) {
      newest = Math.max(newest, exit.getTimestamp());
      String kind = kind(exit.getReason());
      if (kind == null || exit.getTimestamp() <= reported) continue;
      Map<String, Object> metadata = new HashMap<>();
      metadata.put("reason", kind);
      metadata.put("timestamp", exit.getTimestamp());
      metadata.put("pid", exit.getPid());
      metadata.put("processName", exit.getProcessName());
      metadata.put("importance", exit.getImportance());
      metadata.put("status", exit.getStatus());
      Map<String, Object> crash = new HashMap<>();
      crash.put("platform", "android");
      crash.put("source", "android." + kind);
      String description = exit.getDescription();
      crash.put("message", describe(kind) + (description == null ? "" : ": " + description));
      String trace = trace(exit);
      if (trace != null) crash.put("stackTrace", trace);
      crash.put("metadata", metadata);
      found.add(0, crash);
    }
    prefs.edit().putLong("lastExitTimestamp", newest).apply();
    return found;
  }

  private static String kind(int reason) {
    switch (reason) {
      case ApplicationExitInfo.REASON_CRASH:
        return "crash";
      case ApplicationExitInfo.REASON_CRASH_NATIVE:
        return "native_crash";
      case ApplicationExitInfo.REASON_ANR:
        return "anr";
      default:
        return null;
    }
  }

  private static String describe(String kind) {
    switch (kind) {
      case "native_crash":
        return "App crashed in native code";
      case "anr":
        return "App not responding (ANR)";
      default:
        return "App crashed";
    }
  }

  /**
   * The trace Android kept: an ANR's thread dump, or the readable parts of a
   * native crash's tombstone (protobuf, API 31+).
   */
  @RequiresApi(Build.VERSION_CODES.R)
  private static String trace(ApplicationExitInfo exit) {
    try (InputStream in = exit.getTraceInputStream()) {
      if (in == null) return null;
      ByteArrayOutputStream bytes = new ByteArrayOutputStream();
      byte[] buffer = new byte[8192];
      int n;
      while (bytes.size() < MAX_TRACE && (n = in.read(buffer)) > 0) bytes.write(buffer, 0, n);
      byte[] data = bytes.toByteArray();
      return exit.getReason() == ApplicationExitInfo.REASON_CRASH_NATIVE
          ? printable(data)
          : new String(data, StandardCharsets.UTF_8);
    } catch (Exception e) {
      return null;
    }
  }

  /** Runs of 4+ printable characters: a tombstone's frames and abort message. */
  private static String printable(byte[] data) {
    StringBuilder out = new StringBuilder();
    StringBuilder run = new StringBuilder();
    for (byte b : data) {
      if (b >= 0x20 && b < 0x7f) {
        run.append((char) b);
        continue;
      }
      if (run.length() >= 4) out.append(run).append('\n');
      run.setLength(0);
    }
    if (run.length() >= 4) out.append(run);
    return out.toString();
  }
}
