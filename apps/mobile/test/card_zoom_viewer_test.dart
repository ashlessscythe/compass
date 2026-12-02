import 'dart:typed_data';

import 'package:compass/widgets/card_zoom_viewer.dart';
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

CardZoomFace _face() => Future.value(MemoryImage(_png));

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
    await _open(tester, faces: [Future.value()]);
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });
}
