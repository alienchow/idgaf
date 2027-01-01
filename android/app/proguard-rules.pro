# IronIQ Release R8 / ProGuard rules

# Keep IronIQ native Android entry points & MethodChannel bridge
-keep class com.ironiq.ironiq_gym_app.MainActivity { *; }
-keep class com.ironiq.ironiq_gym_app.TextFileReader { *; }
-keep class com.ironiq.ironiq_gym_app.SupplementReminderManager { *; }
-keep class com.ironiq.ironiq_gym_app.SupplementReminderLogic { *; }
-keep class com.ironiq.ironiq_gym_app.SupplementReminderReceiver { *; }
-keep class com.ironiq.ironiq_gym_app.SupplementBootReceiver { *; }

# Keep Flutter engine & plugin channel classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn com.google.android.play.core.**

# Keep WebView JavaScript interfaces (webview_flutter_android)
-keepattributes *Annotation*
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class io.flutter.plugins.webviewflutter.** { *; }

# Keep mobile_scanner & unbundled Google Play Services ML Kit barcode APIs
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }

# Keep enum values() / valueOf() for reflection-based deserialization
-keepclassmembers class * extends java.lang.Enum {
    <fields>;
    public static **[] values();
    public static ** valueOf(java.lang.String);
}
