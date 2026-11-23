import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/engine.dart';
import 'core/history.dart';
import 'core/model_manager.dart';
import 'core/models.dart';
import 'core/settings.dart';
import 'core/speed_profile.dart';
import 'theme.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: AppColors.bg,
    statusBarIconBrightness: Brightness.light,
  ));
  // Device capabilities decide which model files (fp16 or fp32) this phone uses.
  final device = await Engine.instance.deviceInfo();
  gUseFp16Models = device['fp16'] == true;
  await Future.wait([
    AppSettings.instance.init(),
    HistoryStore.instance.init(),
    ModelManager.instance.init(),
    SpeedProfile.instance.init(heapMb: (device['heapMb'] as int?) ?? 256),
  ]);
  runApp(const UpscalerApp());
}

class UpscalerApp extends StatelessWidget {
  const UpscalerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Image Upscaler',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomeScreen(),
    );
  }
}
