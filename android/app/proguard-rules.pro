# Flutter Wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Firebase
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }

# Google Sign-In
-keep class com.google.android.gms.auth.** { *; }

# OneSignal
-keep class com.onesignal.** { *; }

# Retrofit / OkHttp (if using)
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**

# Keep native methods
-keepclasseswithmembernames class * {
    native <methods>;
}

# Plugin berbasis JNI (shared_preferences_android >= 2.5, path_provider_android, package:jni)
# memanggil kode Kotlin dari Dart lewat nama class & signature method apa adanya.
# Tanpa aturan ini R8 mengganti nama class Kotlin stdlib (mis. Continuation -> jg), sehingga
# lookup JNI gagal dengan NoSuchMethodError, SharedPreferences tidak pernah siap, dan
# aplikasi release berhenti di splash sebelum runApp().
-keep class kotlin.Unit { *; }
-keep class kotlin.Result { *; }
-keep class kotlin.Result$* { *; }
-keep class kotlin.coroutines.Continuation { *; }
-keep class kotlin.coroutines.CoroutineContext { *; }
-keep class kotlin.coroutines.CoroutineContext$* { *; }
-keep class kotlin.coroutines.intrinsics.** { *; }
-keep class kotlin.jvm.internal.DefaultConstructorMarker { *; }
-keep class kotlin.enums.EnumEntries { *; }

# Geolocator
-keep class com.baseflow.geolocator.** { *; }

# Flutter Local Notifications
-keep class com.dexterous.** { *; }

# Google Play Core (Deferred Components) - Suppress missing class warnings
# These classes are only needed for Play Store deferred components feature
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.SplitInstallException
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManager
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManagerFactory
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest$Builder
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest
-dontwarn com.google.android.play.core.splitinstall.SplitInstallSessionState
-dontwarn com.google.android.play.core.splitinstall.SplitInstallStateUpdatedListener
-dontwarn com.google.android.play.core.tasks.OnFailureListener
-dontwarn com.google.android.play.core.tasks.OnSuccessListener
-dontwarn com.google.android.play.core.tasks.Task
