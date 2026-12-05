# DevConnect consumer rules, applied to apps that shrink with R8.

# Optional integrations are compileOnly: an app without OkHttp, Apollo,
# gRPC, Compose, Ktor or lifecycle-viewmodel must still build. The SDK only
# touches them when the app uses them.
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn com.apollographql.**
-dontwarn io.grpc.**
-dontwarn androidx.compose.**
-dontwarn androidx.lifecycle.**
-dontwarn io.ktor.**

# The native crash handler's JNI methods are bound by class and method name.
-keep class com.devconnect.plugins.NativeCrashHandler {
    native <methods>;
}

# Read by reflection: the ViewModel store's map (ViewModel discovery), a
# Compose state's value, and square/logcat's logger.
-keepclassmembers class androidx.lifecycle.ViewModelStore {
    *** map;
    *** mMap;
}
-keepclassmembers class * implements androidx.compose.runtime.State {
    public *** getValue();
}
-keep class logcat.LogcatLogger, logcat.LogcatLogger$Companion, logcat.LogPriority {
    *;
}
