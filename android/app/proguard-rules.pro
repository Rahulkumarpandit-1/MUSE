# Flutter & Muse classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class com.muse.muse.** { *; }

# Background Audio & Media Notification
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.just_audio.** { *; }
-keep class com.ryanheise.audio_session.** { *; }
-keep class androidx.media.** { *; }
-keep class androidx.media3.** { *; }

# WebView / Embedded YouTube Player
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class com.pichillilorenzo.flutter_inappwebview_android.** { *; }
-keep class io.flutter.plugins.webviewflutter.** { *; }

# SQLite
-keep class com.tekartik.sqflite.** { *; }

# Prevent warnings from optional desktop/annotation/play-core dependencies
-dontwarn java.lang.invoke.**
-dontwarn org.slf4j.**
-dontwarn com.google.android.play.core.**
