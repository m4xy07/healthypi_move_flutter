// SPDX-License-Identifier: MIT

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:move/ble/watch_faces.dart';
import 'package:move/models/device_info.dart';
import 'package:move/screens/scr_watch_faces.dart';
import 'package:move/theme/hpi_theme.dart';

void main() {
  test('preserves watch firmware face IDs', () {
    expect(WatchFace.values.map((face) => face.name), [
      'digital',
      'minimal',
      'orbit',
      'split',
      'pulse',
      'stride',
      'vitals',
      'meridian',
    ]);
    for (final (index, face) in WatchFace.values.indexed) {
      expect(face.encode(), [index]);
      expect(WatchFace.decode(Uint8List.fromList([index])), face);
    }
  });

  test('rejects missing, extended, and unknown values', () {
    for (final bytes in <List<int>>[
      [],
      [0, 0],
      [8],
      [255],
    ]) {
      expect(
        () => WatchFace.decode(Uint8List.fromList(bytes)),
        throwsFormatException,
      );
    }
  });

  testWidgets('renders and browses faces on a compact phone without a watch', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: HpiTheme.dark(),
        home: ScrWatchFaces(
          device: DeviceInfo(
            macAddress: 'test-watch',
            deviceName: 'Move',
            firstPaired: DateTime(2026),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Watch faces'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Meridian').hitTestable(),
      find.byType(CustomScrollView),
      const Offset(0, -180),
    );
    await tester.tap(find.text('Meridian'));
    await tester.pumpAndSettle();
    expect(find.text('Apply Meridian'), findsOneWidget);
    // Advance the platform timeout. This widget test has no native BLE host.
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
