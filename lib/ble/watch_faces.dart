// SPDX-License-Identifier: MIT

import 'dart:typed_data';

const watchFaceService = 'b13d0031-9418-4f2e-9055-16347895da21';
const watchFaceCharacteristic = 'b13d0032-9418-4f2e-9055-16347895da21';

enum WatchFace {
  digital(0, 'Digital', 'Time, heart rate and steps'),
  minimal(1, 'Minimal', 'Large time and date'),
  orbit(2, 'Orbit', 'Analog hands and date'),
  split(3, 'Split', 'Separate hours and minutes'),
  pulse(4, 'Pulse', 'Heart rate and recent history'),
  stride(5, 'Stride', 'Steps and activity'),
  vitals(6, 'Vitals', 'Blood oxygen, heart rate and HRV'),
  meridian(7, 'Meridian', 'Time, date and battery');

  const WatchFace(this.id, this.title, this.description);
  final int id;
  final String title;
  final String description;

  Uint8List encode() => Uint8List.fromList([id]);

  static WatchFace decode(Uint8List value) {
    if (value.length == 1 && value.first < values.length) {
      return values[value.first];
    }
    throw const FormatException('Unknown watch-face format');
  }
}
