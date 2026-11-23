import 'dart:io';

import 'package:flutter/material.dart';

import '../core/history.dart';
import '../theme.dart';
import 'result_screen.dart';
import 'widgets/common.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = HistoryStore.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My photos'),
        actions: [
          ListenableBuilder(
            listenable: store,
            builder: (context, _) => store.items.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear all',
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Clear history?'),
                          content: const Text(
                              'All enhanced photos stored in the app will be deleted. Photos saved to your gallery stay.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
                          ],
                        ),
                      );
                      if (ok == true) await store.clear();
                    },
                  ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          if (store.items.isEmpty) {
            return const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.photo_library_outlined, size: 56, color: AppColors.stroke),
                SizedBox(height: 12),
                Text('No enhanced photos yet', style: TextStyle(color: AppColors.textDim)),
              ]),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.8,
            ),
            itemCount: store.items.length,
            itemBuilder: (context, i) {
              final it = store.items[i];
              return GestureDetector(
                onTap: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ResultScreen(item: it))),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(File(it.outputPath), fit: BoxFit.cover, cacheWidth: 500),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Color(0xCC000000)],
                            stops: [0.55, 1],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it.label, style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(resolutionLabel(it.width, it.height).split(' · ').first,
                                style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
