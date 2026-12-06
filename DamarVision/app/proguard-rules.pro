# LiteRT / TensorFlow Lite: JNI looks these up by name.
-keep class org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**

# UVCAndroid: native code calls back into these classes.
-keep class com.serenegiant.usb.** { *; }
-keep class com.herohan.uvcapp.** { *; }
-dontwarn com.serenegiant.**
-dontwarn cn.hutool.**
