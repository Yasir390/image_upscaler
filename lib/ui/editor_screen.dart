import 'dart:io';

import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../core/enhance_options.dart';
import '../core/model_manager.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/speed_profile.dart';
import '../theme.dart';
import 'download_sheet.dart';
import 'processing_screen.dart';
import 'widgets/common.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.imagePath, required this.initial});
  final String imagePath;
  final EnhanceOptions initial;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late EnhanceOptions o = widget.initial.copy();
  final settings = AppSettings.instance;
  int _w = 0, _h = 0;

  @override
  void initState() {
    super.initState();
    Engine.instance.imageSize(widget.imagePath).then((s) {
      if (mounted) setState(() { _w = s.$1; _h = s.$2; });
    });
  }

  /// Output size and whether the long-side cap reduced the requested scale.
  (int, int, bool) _estimatedOutput() {
    if (_w == 0) return (0, 0, false);
    final eff = o.effectiveScale(_w, _h, settings.maxOutputLongSide);
    final k = o.upscales(_w, _h, settings.maxOutputLongSide) ? eff : 1.0;
    return ((_w * k).round(), (_h * k).round(), o.scale > 1 && eff < o.scale - 0.01);
  }

  List<ModelId> get _required =>
      o.requiredModels(settings.quality, _w, _h, settings.maxOutputLongSide);

  Future<void> _go() async {
    // First use: the AI models are downloaded once, right here.
    if (!await ensureModels(context, _required)) return;
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProcessingScreen(inputPath: widget.imagePath, options: o.copy()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (ow, oh, capped) = _estimatedOutput();

    return Scaffold(
      appBar: AppBar(title: const Text('Enhance')),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                        color: AppColors.surface,
                        child: Image.file(File(widget.imagePath), fit: BoxFit.contain, cacheWidth: 1600),
                      ),
                    ),
                  ),
                  if (_w > 0)
                    Positioned(left: 12, bottom: 12, child: Pill('$_w×$_h')),
                  if (ow > 0 && !o.isNoop)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: Pill(ow == _w ? 'Already HD' : '→ ${resolutionLabel(ow, oh).split(' · ').first}', filled: true),
                    ),
                ],
              ),
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(top: BorderSide(color: AppColors.stroke)),
            ),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Label('Upscale'),
                  _ScaleSelector(value: o.scale, onChanged: (v) => setState(() => o.scale = v)),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: _ToggleCard(
                        icon: Icons.face_retouching_natural_rounded,
                        title: 'Fix faces',
                        value: o.faces,
                        onChanged: (v) => setState(() => o.faces = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ToggleCard(
                        icon: Icons.palette_rounded,
                        title: 'Colorize',
                        value: o.colorize,
                        onChanged: (v) => setState(() => o.colorize = v),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: _Segment<ContentType>(
                        value: o.content,
                        items: const {ContentType.photo: 'Photo', ContentType.anime: 'Anime / Art'},
                        onChanged: (v) => setState(() => o.content = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Segment<QualityMode>(
                        value: settings.quality,
                        items: const {QualityMode.max: 'Max quality', QualityMode.fast: 'Fast'},
                        onChanged: (v) => setState(() => settings.update((s) => s.quality = v)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Text(
                    [
                      if (ow > 0 && !o.isNoop) 'Output ${resolutionLabel(ow, oh)}',
                      if (capped && (ow == _w))
                        'already HD: faces & colors are enhanced, size kept'
                      else if (capped)
                        'capped at ${_capLabel(settings.maxOutputLongSide)} (Settings)',
                      if (_w > 0 && ModelManager.instance.missing(_required).isNotEmpty)
                        'needs ${formatBytes(ModelManager.instance.bytesOf(ModelManager.instance.missing(_required)))} one-time download',
                    ].join(' · '),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textDim, fontSize: 12.5),
                  ),
                  _EstimateRow(
                    options: o,
                    width: _w,
                    height: _h,
                    onUseFast: () => setState(() => settings.update((s) => s.quality = QualityMode.fast)),
                  ),
                  const SizedBox(height: 12),
                  RedButton(
                    label: 'Enhance now',
                    icon: Icons.auto_awesome_rounded,
                    onPressed: o.isNoop ? null : _go,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "≈ 2 min on this phone", plus a one-tap switch to Fast when Max would be slow.
class _EstimateRow extends StatelessWidget {
  const _EstimateRow({required this.options, required this.width, required this.height, required this.onUseFast});
  final EnhanceOptions options;
  final int width;
  final int height;
  final VoidCallback onUseFast;

  @override
  Widget build(BuildContext context) {
    if (options.isNoop) return const SizedBox.shrink();
    final sp = SpeedProfile.instance;
    final est = sp.estimateSeconds(options, width, height);
    if (est == null) return const SizedBox.shrink();
    final s = AppSettings.instance;
    double? fastEst;
    if (s.quality == QualityMode.max && options.content == ContentType.photo && options.scale > 1 && est > 120) {
      fastEst = sp.estimateSeconds(options, width, height, quality: QualityMode.fast);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.timer_outlined, size: 16, color: est > 300 ? AppColors.red : AppColors.textDim),
            const SizedBox(width: 4),
            Text('≈ ${formatDuration(est)} on this phone',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: est > 300 ? AppColors.red : AppColors.text,
                )),
          ]),
          if (fastEst != null && fastEst < est * 0.6)
            ActionChip(
              onPressed: onUseFast,
              visualDensity: VisualDensity.compact,
              backgroundColor: AppColors.cardHigh,
              side: const BorderSide(color: AppColors.stroke),
              avatar: const Icon(Icons.bolt_rounded, size: 16, color: AppColors.red),
              label: Text('Fast: ≈ ${formatDuration(fastEst)}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

String _capLabel(int longSide) => longSide >= 8000 ? '8K' : longSide >= 4000 ? '4K' : '2K';

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                color: AppColors.textDim, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
      );
}

class _ScaleSelector extends StatelessWidget {
  const _ScaleSelector({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const options = [1, 2, 4, 8];
    return Row(
      children: [
        for (final s in options)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: s == 8 ? 0 : 8),
              child: GestureDetector(
                onTap: () => onChanged(s),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: value == s ? AppColors.redGradient : null,
                    color: value == s ? null : AppColors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: value == s ? Colors.transparent : AppColors.stroke),
                    boxShadow: value == s
                        ? const [BoxShadow(color: AppColors.redGlow, blurRadius: 14)]
                        : null,
                  ),
                  child: Text(
                    s == 1 ? 'Off' : '×$s',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: value == s ? Colors.white : AppColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ToggleCard extends StatelessWidget {
  const _ToggleCard({required this.icon, required this.title, required this.value, required this.onChanged});
  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: value ? AppColors.red.withValues(alpha: 0.12) : AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: value ? AppColors.red : AppColors.stroke, width: value ? 1.5 : 1),
        ),
        child: Row(children: [
          Icon(icon, color: value ? AppColors.red : AppColors.textDim, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ),
          Icon(value ? Icons.check_circle_rounded : Icons.circle_outlined,
              color: value ? AppColors.red : AppColors.stroke, size: 20),
        ]),
      ),
    );
  }
}

class _Segment<T> extends StatelessWidget {
  const _Segment({required this.value, required this.items, required this.onChanged});
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Row(
        children: [
          for (final e in items.entries)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(e.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == e.key ? AppColors.cardHigh : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    e.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: value == e.key ? AppColors.red : AppColors.textDim,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
