# ONNX Runtime: its native code looks up these Java classes and fields by name (JNI),
# so R8 must not rename or remove them.
-keep class ai.onnxruntime.** { *; }
-keepclasseswithmembernames class * { native <methods>; }

# Google ML Kit face detection (bundled model) and the GMS task/dynamite loaders it uses.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common** { *; }
-keep class com.google.android.gms.vision.** { *; }
-keep class com.google.android.gms.dynamite.** { *; }

# Our engine (called from Flutter through platform channels).
-keep class com.yaara.image_upscaller.** { *; }
