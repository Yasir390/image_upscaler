import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'engine.dart';
import 'enhance_options.dart';
import 'model_manager.dart';
import 'models.dart';
import 'settings.dart';

/// Learns how fast this phone runs each model and estimates job durations.
class SpeedProfile {
  SpeedProfile._();
  static final SpeedProfile instance = SpeedProfile._();

  static const _key = 'speed_profile_v1';
  late SharedPreferences _prefs;
  final Map<String, double> _rates = {}; // ModelId.name -> seconds per input MP (per face for GFPGAN)

  /// App memory limit from the device, used to mirror the native output-size cap.
  int heapMb = 256;

  Future<void> init({required int heapMb}) async {
    this.heapMb = heapMb;
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs.getString(_key);
    if (raw != null) {
      (jsonDecode(raw) as Map<String, dynamic>).forEach((k, v) => _rates[k] = (v as num).toDouble());
    }
  }

  double rate(ModelId id) => _rates[id.name] ?? kModels[id]!.secondsPerMp;

  /// Updates rates from a finished job (moving average, so one odd run doesn't dominate).
  Future<void> record(EnhanceOutput out) async {
    final mm = ModelManager.instance;
    for (final p in out.passes) {
      final id = ModelId.values.where((m) => mm.path(m) == p.modelPath).firstOrNull;
      if (id == null || p.pixels < 10000 || p.millis <= 0) continue;
      _blend(id, p.millis / 1000 / (p.pixels / 1e6));
    }
    if (out.faces > 0 && out.faceMillis > 0) {
      _blend(ModelId.face, out.faceMillis / 1000 / out.faces);
    }
    await _prefs.setString(_key, jsonEncode(_rates));
  }

  void _blend(ModelId id, double measured) {
    final old = _rates[id.name];
    _rates[id.name] = old == null ? measured : old * 0.4 + measured * 0.6;
  }

  /// Estimated seconds for [o] on an image of [w]x[h], or null if unknown size.
  double? estimateSeconds(EnhanceOptions o, int w, int h, {QualityMode? quality}) {
    if (w <= 0 || h <= 0) return null;
    final s = AppSettings.instance;
    final q = quality ?? s.quality;
    final eff = o.effectiveScale(w, h, s.maxOutputLongSide);
    final up = o.upscaleModel(q, eff);
    var total = 2.0; // decode, detection, saving
    var inPx = (w * h).toDouble();
    if (up != null) {
      final s1 = kModels[up]!.scale;
      final second = eff > s1 + 0.01 ? (o.secondPassModel(q, eff) ?? up) : null;
      final s2 = second == null ? 1 : (second == ModelId.x2Max ? 2 : kModels[second]!.scale);
      final internal = s1 * s2;
      final maxOut = heapMb * 1024 * 1024 * 0.28 / 4;
      inPx = math.min(inPx, maxOut / (internal * internal));
      total += inPx / 1e6 * rate(up);
      if (second != null) total += inPx * s1 * s1 / 1e6 * rate(second);
    }
    if (o.faces) total += rate(ModelId.face) + 1; // assume one face
    if (o.colorize) total += rate(ModelId.colorize);
    return total;
  }
}

String formatDuration(double seconds) {
  if (seconds < 60) return '${math.max(5, (seconds / 5).round() * 5)} sec';
  final m = seconds / 60;
  if (m < 10) return '${m.toStringAsFixed(m < 3 ? 1 : 0)} min';
  return '${m.round()} min';
}
