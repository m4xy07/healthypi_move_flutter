// SPDX-License-Identifier: MIT

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:move/ble/watch_faces.dart';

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
}
