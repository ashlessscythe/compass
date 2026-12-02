import 'dart:io';

import 'package:flutter/material.dart';

/// Loads one face of a card image for [CardZoomViewer]. Null shows a
/// placeholder.
typedef CardZoomFace = Future<ImageProvider?>;

/// Wraps a cached card image file for [CardZoomViewer].
CardZoomFace cardZoomFaceFromFile(Future<File?> file) async {
  final loaded = await file;
  return loaded == null ? null : FileImage(loaded);
}

/// Opens a full-screen viewer over the card art with pinch, pan and
/// double-tap zoom. Multi-face cards get a Flip button.
Future<void> showCardZoomViewer(
  BuildContext context, {
  required List<CardZoomFace> faces,
  int initialFace = 0,
  String? title,
}) {
  if (faces.isEmpty) {
    return Future.value();
  }
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => CardZoomViewer(
        faces: faces,
        initialFace: initialFace,
        title: title,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// Full-screen zoomable card art. See [showCardZoomViewer].
class CardZoomViewer extends StatefulWidget {
  const CardZoomViewer({
    required this.faces,
    super.key,
    this.initialFace = 0,
    this.title,
  });

  final List<CardZoomFace> faces;
  final int initialFace;
  final String? title;

  /// Zoom level a double tap jumps to.
  static const doubleTapScale = 2.5;

  /// Largest pinch zoom.
  static const maxScale = 5.0;

  @override
  State<CardZoomViewer> createState() => _CardZoomViewerState();
}

class _CardZoomViewerState extends State<CardZoomViewer>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _zoomAnimation;
  Animation<Matrix4>? _zoomTween;
  late int _face = widget.initialFace.clamp(0, widget.faces.length - 1);
  Offset? _doubleTapAt;

  @override
  void initState() {
    super.initState();
    _zoomAnimation =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addListener(() {
          final tween = _zoomTween;
          if (tween != null) {
            _transform.value = tween.value;
          }
        });
  }

  @override
  void dispose() {
    _zoomAnimation.dispose();
    _transform.dispose();
    super.dispose();
  }

  bool get _zoomedIn => _transform.value.getMaxScaleOnAxis() > 1.01;

  void _animateTo(Matrix4 target) {
    _zoomTween = Matrix4Tween(begin: _transform.value, end: target).animate(
      CurvedAnimation(parent: _zoomAnimation, curve: Curves.easeOutCubic),
    );
    _zoomAnimation.forward(from: 0);
  }

  void _onDoubleTap() {
    if (_zoomedIn) {
      _animateTo(Matrix4.identity());
      return;
    }
    final at = _doubleTapAt ?? Offset.zero;
    const s = CardZoomViewer.doubleTapScale;
    // Zoom so the tapped point stays under the finger.
    _animateTo(
      Matrix4.identity()
        ..translateByDouble(-at.dx * (s - 1), -at.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1),
    );
  }

  void _flip() {
    _zoomAnimation.stop();
    _transform.value = Matrix4.identity();
    setState(() => _face = (_face + 1) % widget.faces.length);
  }

  @override
  Widget build(BuildContext context) {
    final multi = widget.faces.length > 1;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('card-zoom-surface'),
              onDoubleTapDown: (details) =>
                  _doubleTapAt = details.localPosition,
              onDoubleTap: _onDoubleTap,
              child: InteractiveViewer(
                transformationController: _transform,
                maxScale: CardZoomViewer.maxScale,
                child: SizedBox.expand(
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 56,
                      ),
                      child: _FaceImage(
                        key: ValueKey(_face),
                        face: widget.faces[_face],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Close',
                      color: Colors.white,
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    if (widget.title != null)
                      Expanded(
                        child: Text(
                          widget.title!,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(
                                context,
                              ).textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                              ),
                        ),
                      )
                    else
                      const Spacer(),
                    if (multi)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _flip,
                        icon: const Icon(Icons.flip),
                        label: Text(
                          'Face ${_face + 1} of ${widget.faces.length}',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FaceImage extends StatelessWidget {
  const _FaceImage({required this.face, super.key});

  final CardZoomFace face;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ImageProvider?>(
      future: face,
      builder: (context, snapshot) {
        final image = snapshot.data;
        if (image == null) {
          return Center(
            child: snapshot.connectionState == ConnectionState.done
                ? const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white54,
                    size: 48,
                  )
                : const CircularProgressIndicator(),
          );
        }
        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image(
              image: image,
              fit: BoxFit.contain,
              semanticLabel: 'Card art',
            ),
          ),
        );
      },
    );
  }
}

/// Small corner badge that hints the art opens in [CardZoomViewer].
class CardZoomHint extends StatelessWidget {
  const CardZoomHint({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color(0x8A000000),
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: EdgeInsets.all(5),
          child: Icon(Icons.zoom_in, color: Colors.white, size: 18),
        ),
      ),
    );
  }
}
