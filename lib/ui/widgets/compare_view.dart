import 'dart:io';

import 'package:flutter/material.dart';

import '../../theme.dart';
import 'common.dart';

/// Before/after slider. Drag anywhere to move the divider.
/// In zoom mode the result can be pinched and panned freely.
class CompareView extends StatefulWidget {
  const CompareView({
    super.key,
    required this.before,
    required this.after,
    required this.aspectRatio,
    this.zoomMode = false,
  });

  final String before;
  final String after;
  final double aspectRatio;
  final bool zoomMode;

  @override
  State<CompareView> createState() => _CompareViewState();
}

class _CompareViewState extends State<CompareView> {
  double _split = 0.5;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final displayW = (c.maxWidth * dpr).round();

      if (widget.zoomMode) {
        return InteractiveViewer(
          minScale: 1,
          maxScale: 12,
          child: Center(
            child: AspectRatio(
              aspectRatio: widget.aspectRatio,
              // Decode bigger than the screen so zooming in shows real detail.
              child: Image.file(File(widget.after), fit: BoxFit.contain,
                  cacheWidth: (displayW * 3).clamp(1, 6000), filterQuality: FilterQuality.medium),
            ),
          ),
        );
      }

      return Center(
        child: AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            void move(Offset local) =>
                setState(() => _split = (local.dx / w).clamp(0.0, 1.0));
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (d) => move(d.localPosition),
              onTapDown: (d) => move(d.localPosition),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(File(widget.after), fit: BoxFit.cover,
                        cacheWidth: displayW, gaplessPlayback: true),
                    ClipRect(
                      clipper: _LeftClipper(_split),
                      child: Image.file(File(widget.before), fit: BoxFit.cover,
                          cacheWidth: displayW, filterQuality: FilterQuality.low),
                    ),
                    Positioned(left: 12, top: 12, child: Opacity(
                      opacity: _split > 0.12 ? 1 : 0, child: const Pill('BEFORE'))),
                    Positioned(right: 12, top: 12, child: Opacity(
                      opacity: _split < 0.88 ? 1 : 0, child: const Pill('AFTER', filled: true))),
                    Positioned(
                      left: w * _split - 1.5,
                      top: 0,
                      bottom: 0,
                      child: Container(width: 3, decoration: const BoxDecoration(
                        color: Colors.white,
                        boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 6)],
                      )),
                    ),
                    Positioned(
                      left: w * _split - 22,
                      top: box.maxHeight / 2 - 22,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: const [BoxShadow(color: AppColors.redGlow, blurRadius: 16)],
                          border: Border.all(color: AppColors.red, width: 3),
                        ),
                        child: const Icon(Icons.compare_arrows_rounded, color: AppColors.red),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      );
    });
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  _LeftClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftClipper old) => old.fraction != fraction;
}
