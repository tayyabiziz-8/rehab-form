# MediaPipe Tasks reads its own protobuf messages by field name at runtime, so R8 must not rename or strip them.
-keep class com.google.mediapipe.** { *; }
-keep class com.google.protobuf.** { *; }
-dontwarn com.google.mediapipe.**
-dontwarn com.google.protobuf.**
# MediaPipe logs through Flogger, which finds its caller by class name on the stack: keep its classes unrenamed.
-keep class com.google.common.flogger.** { *; }
-dontwarn com.google.common.flogger.**
