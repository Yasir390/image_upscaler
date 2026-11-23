import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../core/model_manager.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../theme.dart';
import 'download_sheet.dart';
import 'widgets/common.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final s = AppSettings.instance;
  final mm = ModelManager.instance;
  Map<String, dynamic> _device = {};

  @override
  void initState() {
    super.initState();
    Engine.instance.deviceInfo().then((d) {
      if (mounted) setState(() => _device = d);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([s, mm]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const SectionTitle('Quality'),
            _card([
              _choice<QualityMode>(
                'AI quality',
                'Fast is 3–5× quicker and faces look the same. Max adds crisper background detail.',
                s.quality,
                const {QualityMode.max: 'Max', QualityMode.fast: 'Fast'},
                (v) => s.update((x) => x.quality = v),
              ),
              _divider(),
              _slider(
                'Face enhance strength',
                '${(s.faceStrength * 100).round()}%  ·  lower looks more natural',
                s.faceStrength,
                0.3,
                1.0,
                (v) => s.update((x) => x.faceStrength = v),
              ),
              _divider(),
              _choice<int>(
                'Max output size',
                'Photos are never upscaled past this. Bigger photos skip upscaling and are only enhanced, which is much faster.',
                s.maxOutputLongSide,
                const {2048: '2K', 4096: '4K', 8192: '8K'},
                (v) => s.update((x) => x.maxOutputLongSide = v),
              ),
            ]),
            const SectionTitle('Output'),
            _card([
              _choice<OutputFormat>(
                'File format',
                'PNG is lossless but much larger.',
                s.format,
                const {OutputFormat.jpg: 'JPG', OutputFormat.png: 'PNG'},
                (v) => s.update((x) => x.format = v),
              ),
              if (s.format == OutputFormat.jpg) ...[
                _divider(),
                _slider('JPG quality', '${s.jpegQuality}', s.jpegQuality.toDouble(), 80, 100,
                    (v) => s.update((x) => x.jpegQuality = v.round())),
              ],
            ]),
            const SectionTitle('Performance'),
            _card([
              SwitchListTile(
                value: s.useAccelerator,
                onChanged: (v) => s.update((x) => x.useAccelerator = v),
                title: const Text('Hardware acceleration (beta)',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Uses the phone\'s NPU/GPU via NNAPI when supported. Turn off if results look wrong.',
                    style: TextStyle(color: AppColors.textDim, fontSize: 12.5)),
              ),
              if (_device.isNotEmpty) ...[
                _divider(),
                ListTile(
                  leading: const Icon(Icons.memory_rounded, color: AppColors.red),
                  title: Text('${_device['cores']} CPU cores · ${_device['totalRamMb']} MB RAM'),
                  subtitle: Text('App memory limit ${_device['heapMb']} MB',
                      style: const TextStyle(color: AppColors.textDim)),
                ),
              ],
            ]),
            SectionTitle('AI models',
                trailing: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text('${formatBytes(mm.installedBytes)} downloaded',
                      style: const TextStyle(color: AppColors.textDim, fontSize: 12.5)),
                )),
            _card([
              for (final (i, spec) in kModels.values.indexed) ...[
                if (i > 0) _divider(),
                _modelTile(spec),
              ],
            ]),
            const SectionTitle('About'),
            _card([
              const ListTile(
                leading: Icon(Icons.lock_outline_rounded, color: AppColors.red),
                title: Text('Private by design', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    'All AI runs on your phone. Photos are never uploaded; the internet is only used to download the AI models once.',
                    style: TextStyle(color: AppColors.textDim, fontSize: 12.5)),
              ),
              _divider(),
              ListTile(
                leading: const Icon(Icons.description_outlined, color: AppColors.red),
                title: const Text('Open-source licenses'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Image Upscaler',
                  applicationLegalese:
                      'AI models: Real-ESRGAN (BSD-3-Clause, Xintao Wang et al.), '
                      'GFPGAN (Apache-2.0, Tencent ARC), DDColor (Apache-2.0, Kang et al.). '
                      'Face detection: Google ML Kit.',
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _modelTile(ModelSpec spec) {
    final installed = mm.isInstalled(spec.id);
    final p = mm.progress(spec.id);
    return ListTile(
      title: Text(spec.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${spec.description} · ${spec.sizeLabel}',
          style: const TextStyle(color: AppColors.textDim, fontSize: 12.5)),
      trailing: p != null
          ? SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(value: p, strokeWidth: 3, color: AppColors.red),
            )
          : installed
              ? IconButton(
                  tooltip: 'Delete (frees ${spec.sizeLabel})',
                  icon: const Icon(Icons.delete_outline_rounded, color: AppColors.textDim),
                  onPressed: mm.isDownloading ? null : () => mm.delete(spec.id),
                )
              : IconButton(
                  tooltip: 'Download ${spec.sizeLabel}',
                  icon: const Icon(Icons.download_rounded, color: AppColors.red),
                  onPressed: mm.isDownloading ? null : () => ensureModels(context, [spec.id]),
                ),
    );
  }

  Widget _card(List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.stroke),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      );

  Widget _divider() => const Divider(height: 1, color: AppColors.stroke, indent: 16, endIndent: 16);

  Widget _choice<T>(String title, String sub, T value, Map<T, String> items, ValueChanged<T> onChanged) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(color: AppColors.textDim, fontSize: 12.5)),
          const SizedBox(height: 10),
          SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [for (final e in items.entries) ButtonSegment(value: e.key, label: Text(e.value))],
            selected: {value},
            onSelectionChanged: (v) => onChanged(v.first),
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: AppColors.red,
              selectedForegroundColor: Colors.white,
              foregroundColor: AppColors.text,
              side: const BorderSide(color: AppColors.stroke),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(String title, String valueText, double value, double min, double max,
      ValueChanged<double> onChanged) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          Text(valueText, style: const TextStyle(color: AppColors.textDim, fontSize: 12.5)),
          Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged),
        ],
      ),
    );
  }
}
