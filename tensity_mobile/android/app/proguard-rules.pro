# ProGuard rules for Tensity Pro
# This file is used to configure code obfuscation and shrinking for Android.

# Keep Flutter Rust Bridge classes to prevent FFI linkage failures
-keep class com.tensity.tensity_mobile.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep FFmpegKit classes as it is accessed dynamically
-keep class com.arthenica.ffmpegkit.** { *; }
-dontwarn com.arthenica.ffmpegkit.**

# Keep standard Flutter classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.provider.** { *; }
