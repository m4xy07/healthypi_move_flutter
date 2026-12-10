// SPDX-License-Identifier: MIT

import 'dart:async';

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

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 143,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.black,
          shape: BoxShape.circle,
          border: Border.fromBorderSide(BorderSide(color: Color(0xFF364552))),
        ),
        child: Image.asset(
          'assets/watch_faces/${face.name}.png',
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}
