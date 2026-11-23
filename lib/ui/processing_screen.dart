import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../core/enhance_options.dart';
import '../core/history.dart';
import '../core/settings.dart';
import '../core/speed_profile.dart';
import '../theme.dart';
import 'result_screen.dart';
import 'widgets/common.dart';

class ProcessingScreen extends StatefulWidget {
  const ProcessingScreen({super.key, required this.inputPath, required this.options});
  final String inputPath;
  final EnhanceOptions options;

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _scan =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);
  StreamSubscription<EnhanceProgress>? _sub;
  EnhanceProgress _p = const EnhanceProgress('Preparing', 0, '');
  final _watch = Stopwatch()..start();
  Timer? _ticker;
  String? _error;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _sub = Engine.instance.progress.listen((p) => setState(() => _p = p));
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    _run();
  }

  Future<void> _run() async {
    final history = HistoryStore.instance;
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    try {
      final input = await history.importInput(widget.inputPath, id);
      final ext = AppSettings.instance.format == OutputFormat.png ? 'png' : 'jpg';
      final out = await Engine.instance.enhance(
        inputPath: input,
        outputPath: history.outputPathFor(id, ext),
        options: widget.options,
      );
      final item = HistoryItem(
        id: id,
        inputPath: input,
        outputPath: out.path,
        label: widget.options.label,
        width: out.width,
        height: out.height,
        inputWidth: out.inputWidth,
        inputHeight: out.inputHeight,
        createdAt: DateTime.now(),
      );
      await history.add(item);
      await SpeedProfile.instance.record(out);
      if (!mounted) return;
      final note = widget.options.faces && out.faces == 0 ? 'No faces found – image upscaled only.' : null;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ResultScreen(item: item, note: note)),
      );
    } on EngineException catch (e) {
      if (!mounted) return;
      if (e.cancelled) {
        Navigator.pop(context);
      } else {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _cancel() async {
    setState(() => _cancelling = true);
    await Engine.instance.cancel();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker?.cancel();
    _scan.dispose();
    super.dispose();
  }

  String get _elapsed {
    final s = _watch.elapsed.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final pct = (_p.progress * 100).clamp(0, 100).toStringAsFixed(0);
    return PopScope(
      canPop: _error != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_cancelling) _cancel();
      },
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Blurred backdrop of the photo.
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: Opacity(
                opacity: 0.35,
                child: Image.file(File(widget.inputPath), fit: BoxFit.cover, cacheWidth: 400),
              ),
            ),
            Container(color: AppColors.bg.withValues(alpha: 0.55)),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: _error != null ? _errorView() : _progressView(pct),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _progressView(String pct) {
    return Column(
      children: [
        const SizedBox(height: 12),
        Expanded(
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(
                children: [
                  Image.file(File(widget.inputPath), fit: BoxFit.contain, cacheWidth: 1200),
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _scan,
                      builder: (context, _) => CustomPaint(painter: _ScanPainter(_scan.value)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        Text('$pct%',
            style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w900, height: 1)),
        const SizedBox(height: 8),
        Text(_cancelling ? 'Cancelling…' : _p.stage,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.red)),
        const SizedBox(height: 4),
        Text([if (_p.detail.isNotEmpty) _p.detail, _elapsed].join('  ·  '),
            style: const TextStyle(color: AppColors.textDim)),
        const SizedBox(height: 20),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: _p.progress == 0 ? null : _p.progress,
            minHeight: 8,
            color: AppColors.red,
            backgroundColor: AppColors.stroke,
          ),
        ),
        const SizedBox(height: 14),
        const Text('All processing happens on your phone. Keep the app open.',
            textAlign: TextAlign.center, style: TextStyle(color: AppColors.textDim, fontSize: 12.5)),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: _cancelling ? null : _cancel,
          icon: const Icon(Icons.close_rounded),
          label: const Text('Cancel'),
          style: TextButton.styleFrom(foregroundColor: AppColors.textDim),
        ),
      ],
    );
  }

  Widget _errorView() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.error_outline_rounded, color: AppColors.red, size: 64),
        const SizedBox(height: 16),
        const Text('Something went wrong',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textDim)),
        const SizedBox(height: 28),
        RedButton(label: 'Go back', onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}

class _ScanPainter extends CustomPainter {
  _ScanPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * t;
    final band = Rect.fromLTWH(0, y - 60, size.width, 60);
    canvas.drawRect(
      band,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00FF2E43), Color(0x55FF2E43)],
        ).createShader(band),
    );
    canvas.drawRect(Rect.fromLTWH(0, y - 1.5, size.width, 3), Paint()..color = AppColors.red);
  }

  @override
  bool shouldRepaint(_ScanPainter old) => old.t != t;
}
