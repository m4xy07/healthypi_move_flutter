// SPDX-License-Identifier: MIT

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ble/watch_faces.dart';
import '../models/device_info.dart';
import '../theme/hpi_colors.dart';
import '../utils/connection_manager.dart';

class ScrWatchFaces extends StatefulWidget {
  const ScrWatchFaces({required this.device, super.key});

  final DeviceInfo device;

  @override
  State<ScrWatchFaces> createState() => _ScrWatchFacesState();
}

class _ScrWatchFacesState extends State<ScrWatchFaces> {
  final _connection = ConnectionManager.instance;
  WatchFace _selected = WatchFace.digital;
  WatchFace? _onWatch;
  bool _busy = false;
  int _selectionRevision = 0;
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_update());
  }

  Future<void> _update({WatchFace? apply}) async {
    if (_busy) return;
    final selectionRevision = _selectionRevision;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final device = widget.device;
      await _connection.connect(device.macAddress, name: device.displayName);
      if (!mounted) return;
      if (!_connection.serviceUuids.contains(watchFaceService)) {
        setState(() {
          _onWatch = null;
          _message = 'Install Move Experience firmware to apply faces.';
        });
        return;
      }
      if (_connection.isSmpBusy) {
        setState(
          () =>
              _message =
                  'Try again after the watch finishes syncing or updating.',
        );
        return;
      }
      if (apply != null) {
        await _connection.write(
          watchFaceService,
          watchFaceCharacteristic,
          apply.encode(),
          withoutResponse: false,
        );
      }
      final actual = WatchFace.decode(
        await _connection.read(watchFaceService, watchFaceCharacteristic),
      );
      if (!mounted) return;
      setState(() {
        _onWatch = actual;
        if (apply == null && selectionRevision == _selectionRevision) {
          _selected = actual;
        }
        if (apply != null && actual != apply) {
          _message = 'The watch changed faces during setup. Try again.';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _onWatch = null;
          _message = 'Could not reach the watch. Keep it nearby and try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Watch faces'),
        actions: [
          IconButton(
            tooltip: 'Refresh watch face',
            onPressed: _busy ? null : () => _update(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 14),
              sliver: SliverToBoxAdapter(
                child: Text('Previews use sample readings.'),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              sliver: SliverGrid.builder(
                itemCount: WatchFace.values.length,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 225,
                  mainAxisExtent: 209,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemBuilder: (context, index) {
                  final face = WatchFace.values[index];
                  return _FaceCard(
                    face: face,
                    selected: face == _selected,
                    onWatch: face == _onWatch,
                    onTap:
                        () => setState(() {
                          _selected = face;
                          _selectionRevision++;
                        }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Material(
        color: HpiColors.navBar,
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_busy || _message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_busy ? 'Talking to watch…' : _message!),
                  ),
                ),
              FilledButton(
                onPressed:
                    _busy || _onWatch == _selected
                        ? null
                        : () => _update(apply: _selected),
                child: Text(
                  _onWatch == _selected
                      ? '${_selected.title} is on watch'
                      : 'Apply ${_selected.title}',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FaceCard extends StatelessWidget {
  const _FaceCard({
    required this.face,
    required this.selected,
    required this.onWatch,
    required this.onTap,
  });

  final WatchFace face;
  final bool selected;
  final bool onWatch;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(
        color: selected ? HpiColors.hr : HpiColors.dividerStrong,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '${face.title}. ${face.description}${onWatch ? '. On watch' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: const Color(0xFF151D24),
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
            child: Column(
              children: [
                Expanded(
                  child: RepaintBoundary(
                    child: FittedBox(child: _FacePreview(face: face)),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  onWatch ? '${face.title} · On watch' : face.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  face.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FacePreview extends StatelessWidget {
  const _FacePreview({required this.face});

  final WatchFace face;
  static const _amber = Color(0xFFF4AA53);
  static const _pink = Color(0xFFFF8EAB);
  static const _ice = Color(0xFFA6CBFF);
  static const _mint = Color(0xFF66DC9D);

  Widget _text(String value, double size, {Color color = Colors.white}) => Text(
    value,
    textAlign: TextAlign.center,
    style: TextStyle(
      fontFamily: 'Rubik',
      fontWeight: FontWeight.w500,
      fontSize: size,
      height: 1.05,
      color: color,
    ),
  );

  Widget _stack(List<Widget> items) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (int i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(height: 5),
        items[i],
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final preview = switch (face) {
      WatchFace.digital => _stack([
        _text('THU, DEC 10  ·  74%', 8, color: _ice),
        _text('10:08', 36),
        _text('68 BPM  ·  4,862 STEPS', 8, color: _amber),
      ]),
      WatchFace.minimal => _stack([
        _text('10:08', 36),
        Container(width: 40, height: 1, color: _amber),
        _text('THU, DEC 10', 8, color: HpiColors.onSurfaceVariant),
      ]),
      WatchFace.orbit => const SizedBox.expand(),
      WatchFace.split => _stack([
        _text('10', 37),
        _text('08', 37, color: _amber),
        _text('THU, DEC 10', 8, color: HpiColors.onSurfaceVariant),
      ]),
      WatchFace.pulse => _stack([
        _text('10:08', 14),
        _text('HEART RATE', 8),
        _text('68', 39, color: _pink),
        _text('BPM', 8),
      ]),
      WatchFace.stride => _stack([
        _text('10:08', 14),
        _text('STEPS TODAY', 8),
        _text('4,862', 24, color: _mint),
        _text('2.2 MI  ·  180 KCAL', 8),
      ]),
      WatchFace.vitals => _stack([
        _text('10:08', 15),
        _text('68 BPM       98% SpO₂', 10, color: _ice),
        _text('42 ms HRV     4,862 STEPS', 8, color: _mint),
      ]),
      WatchFace.meridian => _stack([
        _text('THU, DEC 10', 8, color: _ice),
        _text('10:08', 34),
        const SizedBox(
          width: 62,
          child: LinearProgressIndicator(value: .74, minHeight: 3, color: _ice),
        ),
        _text('74%', 8, color: _ice),
      ]),
    };
    return Container(
      width: 143,
      height: 143,
      decoration: BoxDecoration(
        color: Colors.black,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF364552), width: 3),
      ),
      child: Center(
        child: CustomPaint(
          painter:
              face == WatchFace.orbit || face == WatchFace.digital
                  ? _DialPainter(analog: face == WatchFace.orbit)
                  : null,
          child: SizedBox(
            width: 131,
            height: 131,
            child: Center(child: preview),
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  const _DialPainter({required this.analog});

  final bool analog;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .46;
    Offset point(double turn, double distance) {
      final angle = turn * math.pi * 2;
      return center + Offset(math.sin(angle), -math.cos(angle)) * distance;
    }

    final tick = Paint()..strokeCap = StrokeCap.round;
    final count = analog ? 12 : 60;
    for (int i = 0; i < count; i++) {
      final major = i % (analog ? 3 : 5) == 0;
      tick
        ..color =
            analog
                ? (major ? const Color(0xFFBBC9D0) : const Color(0xFF596973))
                : (major ? const Color(0xFF825927) : const Color(0xFF3B2E1F))
        ..strokeWidth = major ? 2 : 1;
      canvas.drawLine(
        point(i / count, radius * (major ? .88 : .95)),
        point(i / count, radius),
        tick,
      );
    }
    if (analog) {
      tick
        ..color = Colors.white
        ..strokeWidth = 4;
      canvas.drawLine(center, point((10 + 8 / 60) / 12, radius * .50), tick);
      tick
        ..color = _FacePreview._amber
        ..strokeWidth = 2.5;
      canvas.drawLine(center, point(8 / 60, radius * .76), tick);
    }
  }

  @override
  bool shouldRepaint(covariant _DialPainter oldDelegate) =>
      oldDelegate.analog != analog;
}
