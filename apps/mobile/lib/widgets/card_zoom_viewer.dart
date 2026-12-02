import 'dart:io';

import 'package:flutter/material.dart';

/// One face of a card for [CardZoomViewer].
///
/// [preview] is shown first (usually the already-cached normal image). When
/// [hd] resolves to an image it replaces the preview without a flash; when it
/// resolves to null (offline, no HD URL) the preview stays.
class CardZoomFace {
  const CardZoomFace({required this.preview, this.hd});

  final Future<ImageProvider?> preview;
  final Future<ImageProvider?>? hd;
}

/// Wraps a cached card image file as an image for [CardZoomFace].
Future<ImageProvider?> cardZoomImageFromFile(Future<File?> file) async {
  final loaded = await file;
  return loaded == null ? null : FileImage(loaded);
}

/// Opens a full-screen viewer over the card art with pinch, pan and
/// double-tap zoom. Multi-face cards get a Flip button. Swiping in any
/// direction (when not zoomed in) or tapping outside the art closes it.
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

  /// A swipe at least this far closes the viewer.
  static const dismissDistance = 96.0;

  /// A flick at least this fast (logical px/s) closes the viewer.
  static const dismissVelocity = 700.0;

  @override
  State<CardZoomViewer> createState() => _CardZoomViewerState();
}

class _CardZoomViewerState extends State<CardZoomViewer>
    with TickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _zoomAnimation;
  Animation<Matrix4>? _zoomTween;
  late int _face = widget.initialFace.clamp(0, widget.faces.length - 1);
  Offset? _doubleTapAt;
  final GlobalKey _imageKey = GlobalKey();

  /// How far the unzoomed art has been dragged toward dismissal.
  Offset _drag = Offset.zero;
  var _dragging = false;
  var _closing = false;
  late final AnimationController _snapBack = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  Animation<Offset>? _snapTween;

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
    _snapBack.addListener(() {
      final tween = _snapTween;
      if (tween != null) {
        setState(() => _drag = tween.value);
      }
    });
  }

  @override
  void dispose() {
    _zoomAnimation.dispose();
    _snapBack.dispose();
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

  void _close() {
    if (_closing) {
      return;
    }
    _closing = true;
    Navigator.of(context).maybePop();
  }

  void _onInteractionStart(ScaleStartDetails details) {
    _snapBack.stop();
    _dragging = details.pointerCount == 1 && !_zoomedIn;
  }

  void _onInteractionUpdate(ScaleUpdateDetails details) {
    if (!_dragging) {
      return;
    }
    if (details.pointerCount > 1) {
      // A second finger means pinch, not swipe.
      _dragging = false;
      _springBack();
      return;
    }
    setState(() => _drag += details.focalPointDelta);
  }

  void _onInteractionEnd(ScaleEndDetails details) {
    if (!_dragging) {
      return;
    }
    _dragging = false;
    final fling =
        details.velocity.pixelsPerSecond.distance >=
        CardZoomViewer.dismissVelocity;
    if (fling || _drag.distance >= CardZoomViewer.dismissDistance) {
      _close();
    } else {
      _springBack();
    }
  }

  void _springBack() {
    if (_drag == Offset.zero) {
      return;
    }
    _snapTween = Tween(begin: _drag, end: Offset.zero).animate(
      CurvedAnimation(parent: _snapBack, curve: Curves.easeOutCubic),
    );
    _snapBack.forward(from: 0);
  }

  void _onTapUp(TapUpDetails details) {
    final box = _imageKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      if (rect.contains(details.globalPosition)) {
        return;
      }
    }
    _close();
  }

  void _flip() {
    _zoomAnimation.stop();
    _transform.value = Matrix4.identity();
    setState(() => _face = (_face + 1) % widget.faces.length);
  }

  @override
  Widget build(BuildContext context) {
    final multi = widget.faces.length > 1;
    // Fade the backdrop as the art is swiped away.
    final fade = (_drag.distance / 400).clamp(0.0, 0.7);
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 1 - fade),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('card-zoom-surface'),
              onDoubleTapDown: (details) =>
                  _doubleTapAt = details.localPosition,
              onDoubleTap: _onDoubleTap,
              onTapUp: _onTapUp,
              child: InteractiveViewer(
                transformationController: _transform,
                maxScale: CardZoomViewer.maxScale,
                onInteractionStart: _onInteractionStart,
                onInteractionUpdate: _onInteractionUpdate,
                onInteractionEnd: _onInteractionEnd,
                child: Transform.translate(
                  offset: _drag,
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
                          imageKey: _imageKey,
                        ),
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
                      onPressed: _close,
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
  const _FaceImage({required this.face, required this.imageKey, super.key});

  final CardZoomFace face;
  final GlobalKey imageKey;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ImageProvider?>(
      future: face.preview,
      builder: (context, preview) => FutureBuilder<ImageProvider?>(
        future: face.hd,
        builder: (context, hd) {
          final image = hd.data ?? preview.data;
          if (image == null) {
            final waiting =
                preview.connectionState != ConnectionState.done ||
                (face.hd != null && hd.connectionState != ConnectionState.done);
            return Center(
              child: waiting
                  ? const CircularProgressIndicator()
                  : const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white54,
                      size: 48,
                    ),
            );
          }
          return Center(
            // Cards are 63x88mm; fill the screen at that ratio even when the
            // image has fewer pixels than the screen.
            child: AspectRatio(
              aspectRatio: 63 / 88,
              child: ClipRRect(
                key: imageKey,
                borderRadius: BorderRadius.circular(16),
                child: Image(
                  image: image,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  // Keep the preview on screen while the HD image decodes.
                  gaplessPlayback: true,
                  semanticLabel: 'Card art',
                ),
              ),
            ),
          );
        },
      ),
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
