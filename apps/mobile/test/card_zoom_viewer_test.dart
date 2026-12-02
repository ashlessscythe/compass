import 'dart:typed_data';

import 'package:compass/widgets/card_zoom_viewer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 1x1 transparent PNG.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

CardZoomFace _face() => CardZoomFace(preview: Future.value(MemoryImage(_png)));

Future<void> _open(
  WidgetTester tester, {
  required List<CardZoomFace> faces,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showCardZoomViewer(
              context,
              faces: faces,
              title: 'Lightning Bolt',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

double _scale(WidgetTester tester) => tester
    .widget<InteractiveViewer>(find.byType(InteractiveViewer))
    .transformationController!
    .value
    .getMaxScaleOnAxis();

void main() {
  testWidgets('double tap zooms in and a second double tap resets', (
    tester,
  ) async {
    await _open(tester, faces: [_face()]);
    expect(find.text('Lightning Bolt'), findsOneWidget);
    expect(_scale(tester), 1);

    final surface = find.byKey(const ValueKey('card-zoom-surface'));
    await tester.tap(surface);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(surface);
    await tester.pumpAndSettle();
    expect(_scale(tester), closeTo(CardZoomViewer.doubleTapScale, 0.001));

    await tester.tap(surface);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(surface);
    await tester.pumpAndSettle();
    expect(_scale(tester), closeTo(1, 0.001));
  });

  testWidgets('pinch zooms the art', (tester) async {
    await _open(tester, faces: [_face()]);
    final center = tester.getCenter(find.byType(InteractiveViewer));
    final a = await tester.startGesture(center - const Offset(20, 0));
    final b = await tester.startGesture(center + const Offset(20, 0));
    await tester.pump();
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(_scale(tester), greaterThan(1.5));
  });

  testWidgets('multi-face cards flip and reset zoom', (tester) async {
    await _open(tester, faces: [_face(), _face()]);
    expect(find.text('Face 1 of 2'), findsOneWidget);

    final surface = find.byKey(const ValueKey('card-zoom-surface'));
    await tester.tap(surface);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(surface);
    await tester.pumpAndSettle();
    expect(_scale(tester), greaterThan(1));

    await tester.tap(find.text('Face 1 of 2'));
    await tester.pumpAndSettle();
    expect(find.text('Face 2 of 2'), findsOneWidget);
    expect(_scale(tester), 1);
  });

  testWidgets('single-face cards have no flip and close returns', (
    tester,
  ) async {
    await _open(tester, faces: [_face()]);
    expect(find.byIcon(Icons.flip), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(CardZoomViewer), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a missing image shows a placeholder', (tester) async {
    await _open(tester, faces: [CardZoomFace(preview: Future.value())]);
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });

  for (final direction in const [
    Offset(0, 300),
    Offset(0, -300),
    Offset(-300, 0),
    Offset(300, 0),
  ]) {
    testWidgets('swiping $direction closes the viewer', (tester) async {
      await _open(tester, faces: [_face()]);
      await tester.drag(
        find.byKey(const ValueKey('card-zoom-surface')),
        direction,
      );
      await tester.pumpAndSettle();
      expect(find.byType(CardZoomViewer), findsNothing);
    });
  }

  testWidgets('a short slow drag springs back instead of closing', (
    tester,
  ) async {
    await _open(tester, faces: [_face()]);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(InteractiveViewer)),
    );
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(CardZoomViewer), findsOneWidget);
    final translate = tester.widget<Transform>(
      find
          .descendant(
            of: find.byType(InteractiveViewer),
            matching: find.byType(Transform),
          )
          .last,
    );
    expect(translate.transform.getTranslation().length, closeTo(0, 0.001));
  });

  testWidgets('dragging while zoomed in pans instead of closing', (
    tester,
  ) async {
    await _open(tester, faces: [_face()]);
    final surface = find.byKey(const ValueKey('card-zoom-surface'));
    await tester.tap(surface);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(surface);
    await tester.pumpAndSettle();
    expect(_scale(tester), greaterThan(1));

    await tester.drag(surface, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(CardZoomViewer), findsOneWidget);
  });

  testWidgets('tapping outside the art closes the viewer', (tester) async {
    await _open(tester, faces: [_face()]);
    final art = tester.getRect(find.byType(Image));
    expect(art.left, greaterThan(20));
    await tester.tapAt(Offset(art.left / 2, art.center.dy));
    // Wait out the double-tap window before the tap counts.
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(CardZoomViewer), findsNothing);
  });

  testWidgets('tapping the art itself keeps the viewer open', (tester) async {
    await _open(tester, faces: [_face()]);
    await tester.tap(find.byType(Image));
    // Wait out the double-tap window before the tap counts.
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(CardZoomViewer), findsOneWidget);
  });

  testWidgets('the HD image replaces the preview once loaded', (tester) async {
    final preview = MemoryImage(_png);
    final hd = MemoryImage(Uint8List.fromList(_png));
    await _open(
      tester,
      faces: [
        CardZoomFace(
          preview: Future.value(preview),
          hd: Future.value(hd),
        ),
      ],
    );
    expect(tester.widget<Image>(find.byType(Image)).image, same(hd));
  });

  testWidgets('a missing HD image keeps the preview', (tester) async {
    final preview = MemoryImage(_png);
    await _open(
      tester,
      faces: [
        CardZoomFace(preview: Future.value(preview), hd: Future.value()),
      ],
    );
    expect(tester.widget<Image>(find.byType(Image)).image, same(preview));
  });
}
