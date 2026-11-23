import 'package:flutter/services.dart';

import 'enhance_options.dart';
import 'model_manager.dart';
import 'models.dart';
import 'settings.dart';

class EnhanceProgress {
  const EnhanceProgress(this.stage, this.progress, this.detail);
  final String stage;
  final double progress;
  final String detail;
}

class EnhanceOutput {
  const EnhanceOutput({
    required this.path,
    required this.width,
    required this.height,
    required this.faces,
    required this.inputWidth,
    required this.inputHeight,
    this.passes = const [],
    this.faceMillis = 0,
  });
  final String path;
  final int width;
  final int height;
  final int faces;
  final int inputWidth;
  final int inputHeight;
  final List<PassTiming> passes;
  final int faceMillis;
}

class PassTiming {
  const PassTiming(this.modelPath, this.pixels, this.millis);
  final String modelPath;
  final int pixels;
  final int millis;
}

class EngineException implements Exception {
  EngineException(this.code, this.message);
  final String code;
  final String message;
  bool get cancelled => code == 'cancelled';
  @override
  String toString() => message;
}

/// Bridge to the native (Kotlin) AI engine. All processing happens on-device.
class Engine {
  Engine._();
  static final Engine instance = Engine._();

  static const _method = MethodChannel('com.yaara.image_upscaller/engine');
  static const _events = EventChannel('com.yaara.image_upscaller/progress');

  late final Stream<EnhanceProgress> progress = _events
      .receiveBroadcastStream()
      .map((e) {
        final m = e as Map;
        return EnhanceProgress(
          m['stage'] as String? ?? '',
          (m['progress'] as num?)?.toDouble() ?? 0,
          m['detail'] as String? ?? '',
        );
      })
      .asBroadcastStream();

  Future<EnhanceOutput> enhance({
    required String inputPath,
    required String outputPath,
    required EnhanceOptions options,
  }) async {
    final s = AppSettings.instance;
    final mm = ModelManager.instance;
    // Same planning as the native side: requested scale, capped by the long-side limit.
    final (w, h) = await imageSize(inputPath);
    final eff = options.effectiveScale(w, h, s.maxOutputLongSide);
    final up = options.upscaleModel(s.quality, eff);
    final second = options.secondPassModel(s.quality, eff);
    try {
      final r = await _method.invokeMapMethod<String, dynamic>('enhance', {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'format': s.format.name,
        'jpegQuality': s.jpegQuality,
        'targetScale': options.scale,
        'upscaleModelPath': up == null ? null : mm.path(up),
        'upscaleModelScale': up == null ? 1 : kModels[up]!.scale,
        'secondPassModelPath': second == null ? null : mm.path(second),
        'faceModelPath': options.faces ? mm.path(ModelId.face) : null,
        'faceStrength': s.faceStrength,
        'colorizeModelPath': options.colorize ? mm.path(ModelId.colorize) : null,
        'useAccelerator': s.useAccelerator,
        'maxOutputLongSide': s.maxOutputLongSide,
      });
      return EnhanceOutput(
        path: r!['path'] as String,
        width: r['width'] as int,
        height: r['height'] as int,
        faces: r['faces'] as int,
        inputWidth: r['inputWidth'] as int,
        inputHeight: r['inputHeight'] as int,
        passes: [
          for (final p in (r['passes'] as List? ?? const []).cast<Map>())
            PassTiming(p['model'] as String, (p['pixels'] as num).toInt(), (p['ms'] as num).toInt()),
        ],
        faceMillis: (r['faceMs'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException catch (e) {
      throw EngineException(e.code, e.message ?? 'Processing failed');
    }
  }

  Future<void> cancel() => _method.invokeMethod('cancel');

  /// Width/height as displayed (EXIF rotation applied).
  Future<(int, int)> imageSize(String path) async {
    final m = await _method.invokeMapMethod<String, dynamic>('imageInfo', {'path': path});
    return ((m?['width'] as int?) ?? 0, (m?['height'] as int?) ?? 0);
  }

  Future<Map<String, dynamic>> deviceInfo() async =>
      (await _method.invokeMapMethod<String, dynamic>('deviceInfo')) ?? {};
}
