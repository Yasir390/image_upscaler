import 'dart:io';

import 'package:flutter/material.dart';

import '../core/model_manager.dart';
import '../core/models.dart';
import '../theme.dart';
import 'widgets/common.dart';

/// Shows the one-time download sheet when [required] models are missing.
/// Returns true when they are all installed.
Future<bool> ensureModels(BuildContext context, List<ModelId> required) async {
  final missing = ModelManager.instance.missing(required);
  if (missing.isEmpty) return true;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _DownloadSheet(missing: missing),
  );
  return ok == true;
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({required this.missing});
  final List<ModelId> missing;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  final mm = ModelManager.instance;
  bool _running = false;
  String? _error;

  Future<void> _start() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      await mm.download(widget.missing);
      if (mounted) Navigator.pop(context, true);
    } on DownloadCancelled {
      if (mounted) setState(() => _running = false);
    } on ModelUnavailable catch (e) {
      _fail(e.toString());
    } on SocketException {
      _fail('No internet connection. Connect to Wi-Fi or mobile data and tap Download again.');
    } catch (e) {
      _fail('Download interrupted. Tap Download to continue where it stopped.\n($e)');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _running = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = mm.bytesOf(widget.missing);
    return PopScope(
      canPop: !_running,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: ListenableBuilder(
            listenable: mm,
            builder: (context, _) {
              final done = widget.missing.where(mm.isInstalled).fold<double>(0, (s, id) => s + kModels[id]!.sizeBytes);
              final active = widget.missing.fold<double>(
                  0, (s, id) => s + (mm.progress(id) ?? 0) * kModels[id]!.sizeBytes);
              final overall = total == 0 ? 0.0 : ((done + active) / total).clamp(0.0, 1.0);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.download_for_offline_rounded, color: AppColors.red, size: 48),
                  const SizedBox(height: 12),
                  const Text('Download AI models',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text(
                    'One-time download of ${formatBytes(total)}. After that the AI runs fully on your '
                    'phone, works offline, and your photos never leave your device.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textDim, height: 1.4),
                  ),
                  const SizedBox(height: 18),
                  for (final id in widget.missing) _row(kModels[id]!),
                  if (_running) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: overall,
                        minHeight: 8,
                        color: AppColors.red,
                        backgroundColor: AppColors.stroke,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${formatBytes((done + active).round())} of ${formatBytes(total)}  ·  ${(overall * 100).toStringAsFixed(0)}%',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textDim, fontSize: 12.5),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 13)),
                  ],
                  const SizedBox(height: 18),
                  RedButton(
                    label: _running
                        ? 'Downloading…'
                        : _error != null
                            ? 'Try again'
                            : 'Download ${formatBytes(total)}',
                    icon: Icons.download_rounded,
                    onPressed: _running ? null : _start,
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () {
                      if (_running) {
                        mm.cancelDownloads();
                      } else {
                        Navigator.pop(context, false);
                      }
                    },
                    child: Text(_running ? 'Pause download' : 'Not now',
                        style: const TextStyle(color: AppColors.textDim)),
                  ),
                  const Text('Tip: use Wi-Fi. A paused download continues where it stopped.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textDim, fontSize: 12)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _row(ModelSpec spec) {
    final p = mm.progress(spec.id);
    final done = mm.isInstalled(spec.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: done ? AppColors.success.withValues(alpha: 0.6) : AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(done ? Icons.check_circle_rounded : Icons.memory_rounded,
                color: done ? AppColors.success : AppColors.red, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(spec.name, style: const TextStyle(fontWeight: FontWeight.w800))),
            Text(
              done ? 'Ready' : p != null ? '${(p * 100).toStringAsFixed(0)}%' : spec.sizeLabel,
              style: TextStyle(color: done ? AppColors.success : AppColors.textDim, fontSize: 13),
            ),
          ]),
          const SizedBox(height: 4),
          Text(spec.description, style: const TextStyle(color: AppColors.textDim, fontSize: 13)),
          if (p != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: p,
                minHeight: 5,
                color: AppColors.red,
                backgroundColor: AppColors.stroke,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
