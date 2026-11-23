import 'dart:math' as math;

import 'models.dart';
import 'settings.dart';

enum ContentType { photo, anime }

/// Below this effective factor super-resolution is skipped (mirrors EnhancePipeline.MIN_UPSCALE).
const double kMinUpscale = 1.25;

/// What the user asked for in the editor.
class EnhanceOptions {
  EnhanceOptions({
    this.scale = 2,
    this.faces = true,
    this.colorize = false,
    this.content = ContentType.photo,
  });

  int scale; // 1, 2, 4, 8 (requested)
  bool faces;
  bool colorize;
  ContentType content;

  bool get isNoop => scale == 1 && !faces && !colorize;

  EnhanceOptions copy() =>
      EnhanceOptions(scale: scale, faces: faces, colorize: colorize, content: content);

  /// Factor actually applied to a [w]x[h] image: the requested scale, but never past
  /// the long-side cap. Below [kMinUpscale] no upscaling happens at all.
  double effectiveScale(int w, int h, int maxLongSide) {
    final long = math.max(w, h);
    if (long <= 0) return scale.toDouble();
    return math.min(scale.toDouble(), maxLongSide / long);
  }

  bool upscales(int w, int h, int maxLongSide) =>
      scale > 1 && effectiveScale(w, h, maxLongSide) >= kMinUpscale;

  /// The primary upscaling model for an effective factor [eff], or null when not upscaling.
  ModelId? upscaleModel(QualityMode quality, double eff) {
    if (scale <= 1 || eff < kMinUpscale) return null;
    if (content == ContentType.anime) return ModelId.x4Anime;
    if (quality == QualityMode.fast) return ModelId.x4Fast;
    return eff <= 2.01 ? ModelId.x2Max : ModelId.x4Max;
  }

  /// Second pass when [eff] is beyond ×4 (max-quality photo mode uses the x2 model).
  ModelId? secondPassModel(QualityMode quality, double eff) {
    if (eff <= 4.01) return null;
    if (content == ContentType.photo && quality == QualityMode.max) return ModelId.x2Max;
    return null; // the primary x4 model runs twice and the result is resized
  }

  /// Models a job on a [w]x[h] image needs (downloaded before processing).
  List<ModelId> requiredModels(QualityMode quality, int w, int h, int maxLongSide) {
    final eff = effectiveScale(w, h, maxLongSide);
    return [
      ?upscaleModel(quality, eff),
      ?secondPassModel(quality, eff),
      if (faces) ModelId.face,
      if (colorize) ModelId.colorize,
    ];
  }

  String get label {
    final parts = <String>[
      if (scale > 1) '×$scale',
      if (faces) 'Face',
      if (colorize) 'Color',
      if (content == ContentType.anime) 'Anime',
    ];
    return parts.isEmpty ? 'Original' : parts.join(' · ');
  }
}
