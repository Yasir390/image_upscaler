import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/enhance_options.dart';
import '../theme.dart';
import 'editor_screen.dart';

final _picker = ImagePicker();

/// Picks a photo (gallery or camera) and opens the editor with [options].
Future<void> pickAndEdit(BuildContext context, EnhanceOptions options, {ImageSource? source}) async {
  source ??= await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _SourceTile(
            icon: Icons.photo_library_rounded,
            title: 'Choose from gallery',
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
          const SizedBox(height: 10),
          _SourceTile(
            icon: Icons.photo_camera_rounded,
            title: 'Take a photo',
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
        ]),
      ),
    ),
  );
  if (source == null) return;
  final file = await _picker.pickImage(source: source, requestFullMetadata: false);
  if (file == null || !context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => EditorScreen(imagePath: file.path, initial: options)),
  );
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.red.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppColors.red),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textDim),
        onTap: onTap,
      ),
    );
  }
}
