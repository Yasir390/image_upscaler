import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum QualityMode { max, fast }

enum OutputFormat { jpg, png }

class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final AppSettings instance = AppSettings._();

  late SharedPreferences _prefs;

  /// Fast is the default: 3-5x quicker on mid-range phones, and faces (GFPGAN) look the same.
  QualityMode quality = QualityMode.fast;
  OutputFormat format = OutputFormat.jpg;
  int jpegQuality = 95;
  double faceStrength = 0.8;
  bool useAccelerator = false;

  /// The final image's long side never grows past this (2K / 4K / 8K). Photos already
  /// this big skip upscaling and only get enhanced, which keeps big camera photos fast.
  int maxOutputLongSide = 4096;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    // "quality2": new key so earlier installs also start on the faster default.
    quality = QualityMode.values[_prefs.getInt('quality2') ?? QualityMode.fast.index];
    format = OutputFormat.values[_prefs.getInt('format') ?? 0];
    jpegQuality = _prefs.getInt('jpegQuality') ?? 95;
    faceStrength = _prefs.getDouble('faceStrength') ?? 0.8;
    useAccelerator = _prefs.getBool('useAccelerator') ?? false;
    maxOutputLongSide = _prefs.getInt('maxOutputLong') ?? 4096;
  }

  void update(void Function(AppSettings s) change) {
    change(this);
    _prefs.setInt('quality2', quality.index);
    _prefs.setInt('format', format.index);
    _prefs.setInt('jpegQuality', jpegQuality);
    _prefs.setDouble('faceStrength', faceStrength);
    _prefs.setBool('useAccelerator', useAccelerator);
    _prefs.setInt('maxOutputLong', maxOutputLongSide);
    notifyListeners();
  }
}
