import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/enhance_options.dart';
import '../core/history.dart';
import '../theme.dart';
import 'history_screen.dart';
import 'pick_image.dart';
import 'result_screen.dart';
import 'settings_screen.dart';
import 'widgets/common.dart';

class _Tool {
  const _Tool(this.title, this.subtitle, this.icon, this.options);
  final String title;
  final String subtitle;
  final IconData icon;
  final EnhanceOptions Function() options;
}

final _tools = <_Tool>[
  _Tool('Auto Enhance', 'Sharpen + fix faces', Icons.auto_awesome_rounded,
      () => EnhanceOptions(scale: 2, faces: true)),
  _Tool('Upscale 4×', 'Up to 8K detail', Icons.open_in_full_rounded,
      () => EnhanceOptions(scale: 4, faces: false)),
  _Tool('Face Restore', 'Blurry selfies & groups', Icons.face_retouching_natural_rounded,
      () => EnhanceOptions(scale: 1, faces: true)),
  _Tool('Old Photo', 'Restore old memories', Icons.history_edu_rounded,
      () => EnhanceOptions(scale: 2, faces: true)),
  _Tool('Colorize', 'B&W photos to color', Icons.palette_rounded,
      () => EnhanceOptions(scale: 2, faces: true, colorize: true)),
  _Tool('Anime / Art', 'Drawings & cartoons', Icons.brush_rounded,
      () => EnhanceOptions(scale: 4, faces: false, content: ContentType.anime)),
];

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _header(context)),
            SliverToBoxAdapter(child: _hero(context)),
            const SliverToBoxAdapter(child: SectionTitle('AI Tools')),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid.builder(
                itemCount: _tools.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.35,
                ),
                itemBuilder: (context, i) => _ToolCard(tool: _tools[i]),
              ),
            ),
            SliverToBoxAdapter(child: _recent(context)),
            // Keep the last row clear of the system navigation bar.
            SliverToBoxAdapter(
              child: SizedBox(height: 32 + MediaQuery.viewPaddingOf(context).bottom),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: AppColors.redGradient,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [BoxShadow(color: AppColors.redGlow, blurRadius: 14)],
            ),
            child: const Icon(Icons.hd_rounded, color: Colors.white),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: 'Upscale', style: TextStyle(fontWeight: FontWeight.w900)),
              TextSpan(text: ' AI', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.red)),
            ]), style: TextStyle(fontSize: 24)),
          ),
          IconButton(
            tooltip: 'History',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
            icon: const Icon(Icons.photo_library_outlined),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
    );
  }

  Widget _hero(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            colors: [Color(0xFF2A0008), Color(0xFF12000A), Color(0xFF0A0A0F)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: AppColors.red.withValues(alpha: 0.35)),
          boxShadow: const [BoxShadow(color: Color(0x33FF2E43), blurRadius: 30, offset: Offset(0, 10))],
        ),
        child: Stack(
          children: [
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 160,
                height: 160,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [Color(0x66FF2E43), Color(0x00FF2E43)]),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Wrap(spacing: 6, runSpacing: 6, children: [
                    Pill('FREE', filled: true),
                    Pill('UNLIMITED'),
                    Pill('ON-DEVICE'),
                  ]),
                  const SizedBox(height: 16),
                  const Text('Make any photo\nsharp & HD',
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, height: 1.1)),
                  const SizedBox(height: 8),
                  const Text('Fix blurry, old and low-res photos with AI.\nYour photos never leave your phone.',
                      style: TextStyle(color: AppColors.textDim, height: 1.4)),
                  const SizedBox(height: 20),
                  Row(children: [
                    Expanded(
                      child: RedButton(
                        label: 'Pick photo',
                        icon: Icons.add_photo_alternate_rounded,
                        onPressed: () => pickAndEdit(context, _tools[0].options(), source: ImageSource.gallery),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 58,
                      height: 58,
                      child: Tooltip(
                        message: 'Take a photo',
                        child: OutlinedButton(
                          onPressed: () =>
                              pickAndEdit(context, _tools[0].options(), source: ImageSource.camera),
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            foregroundColor: AppColors.text,
                            backgroundColor: AppColors.card,
                            side: const BorderSide(color: AppColors.stroke),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                          ),
                          child: const Icon(Icons.photo_camera_rounded),
                        ),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recent(BuildContext context) {
    final store = HistoryStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (store.items.isEmpty) return const SizedBox.shrink();
        final items = store.items.take(10).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle(
              'Recent',
              trailing: TextButton(
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
                child: const Text('See all'),
              ),
            ),
            SizedBox(
              height: 132,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final it = items[i];
                  return GestureDetector(
                    onTap: () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => ResultScreen(item: it))),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(children: [
                        Image.file(File(it.outputPath),
                            width: 110, height: 132, fit: BoxFit.cover, cacheWidth: 300),
                        Positioned(left: 6, bottom: 6, child: Pill(it.label.split(' · ').first)),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.tool});
  final _Tool tool;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => pickAndEdit(context, tool.options()),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.stroke),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: AppColors.red.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(tool.icon, color: AppColors.red, size: 22),
              ),
              const Spacer(),
              Text(tool.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              const SizedBox(height: 2),
              Text(tool.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.textDim, fontSize: 12.5)),
            ],
          ),
        ),
      ),
    );
  }
}
