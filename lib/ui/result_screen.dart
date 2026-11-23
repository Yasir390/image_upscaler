import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../core/enhance_options.dart';
import '../core/history.dart';
import '../theme.dart';
import 'editor_screen.dart';
import 'widgets/common.dart';
import 'widgets/compare_view.dart';

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key, required this.item, this.note});
  final HistoryItem item;
  final String? note;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  bool _zoom = false;
  bool _saving = false;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    if (widget.note != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => showSnack(context, widget.note!));
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      if (!await Gal.hasPermission(toAlbum: true)) await Gal.requestPermission(toAlbum: true);
      await Gal.putImage(widget.item.outputPath, album: 'Image Upscaler');
      setState(() => _saved = true);
      if (mounted) showSnack(context, 'Saved to gallery in full quality');
    } on GalException catch (e) {
      if (mounted) showSnack(context, 'Could not save: ${e.type.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    await SharePlus.instance.share(ShareParams(files: [XFile(widget.item.outputPath)]));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this result?'),
        content: const Text('It will be removed from your history. Copies saved to the gallery stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await HistoryStore.instance.remove(widget.item);
    if (mounted) Navigator.pop(context);
  }

  void _enhanceAgain() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          imagePath: widget.item.outputPath,
          initial: EnhanceOptions(scale: 2, faces: false),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Result'),
        actions: [
          IconButton(
            tooltip: _zoom ? 'Compare' : 'Zoom',
            onPressed: () => setState(() => _zoom = !_zoom),
            icon: Icon(_zoom ? Icons.compare_rounded : Icons.zoom_in_rounded),
          ),
          PopupMenuButton<String>(
            color: AppColors.cardHigh,
            onSelected: (v) {
              if (v == 'again') _enhanceAgain();
              if (v == 'delete') _delete();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'again', child: Text('Enhance result again')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: File(it.outputPath).existsSync()
                    ? CompareView(
                        before: it.inputPath,
                        after: it.outputPath,
                        aspectRatio: it.width / it.height,
                        zoomMode: _zoom,
                      )
                    : const Center(child: Text('File missing')),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(
                children: [
                  Expanded(child: _ResBox(title: 'Before', value: '${it.inputWidth}×${it.inputHeight}')),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(Icons.arrow_forward_rounded, color: AppColors.red),
                  ),
                  Expanded(
                    child: _ResBox(
                      title: 'After',
                      value: '${it.width}×${it.height}',
                      highlight: true,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: GhostButton(label: 'Share', icon: Icons.share_rounded, onPressed: _share),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: RedButton(
                      height: 54,
                      label: _saved ? 'Saved' : (_saving ? 'Saving…' : 'Save HD'),
                      icon: _saved ? Icons.check_rounded : Icons.download_rounded,
                      onPressed: _saving || _saved ? null : _save,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResBox extends StatelessWidget {
  const _ResBox({required this.title, required this.value, this.highlight = false});
  final String title;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: highlight ? AppColors.red.withValues(alpha: 0.12) : AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: highlight ? AppColors.red : AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(),
              style: const TextStyle(
                  fontSize: 11, color: AppColors.textDim, fontWeight: FontWeight.w800, letterSpacing: 1)),
          const SizedBox(height: 2),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
