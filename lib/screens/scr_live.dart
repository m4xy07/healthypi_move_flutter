// Copyright (c) 2024-2026 ProtoCentral
// SPDX-License-Identifier: MIT

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../globals.dart';
import '../models/device_info.dart';
import '../theme/hpi_colors.dart';
import '../theme/hpi_text.dart';
import '../ui/adaptive/breakpoints.dart';
import '../ui/charts/hpi_sweep_waveform.dart';
import '../ui/components/hpi_components.dart';
import '../utils/connection_manager.dart';
import '../utils/device_manager.dart';

/// Live signals (handoff 1f; 4b dual-signal on tablets).
///
/// Streams the selected signal over the custom GATT characteristics via
/// [ConnectionManager] — the same primitives the legacy live screen uses
/// (subscribe + host-endian Int32/Uint32 parse) — and renders it with the
/// monitor-style sweep. On expanded widths two channels stack on a shared
/// timebase (4b). Stat values that need derivation the app doesn't do yet
/// (RR interval, leads-on) are shown as "—" rather than invented.
class ScrLive extends StatefulWidget {
  const ScrLive({this.active = true, super.key});

  final bool active;

  @override
  State<ScrLive> createState() => _ScrLiveState();
}

/// A streamable signal: its GATT route, sample decoding, and identity color.
enum LiveSignal { ecg, ppg, gsr }

extension on LiveSignal {
  String get label => switch (this) {
        LiveSignal.ecg => 'ECG',
        LiveSignal.ppg => 'PPG',
        LiveSignal.gsr => 'GSR',
      };

  Color get color => switch (this) {
        LiveSignal.ecg => HpiColors.hr,
        LiveSignal.ppg => HpiColors.spo2,
        LiveSignal.gsr => HpiColors.eda,
      };

  String get service => switch (this) {
        LiveSignal.ecg => hPi4Global.UUID_ECG_SERVICE,
        LiveSignal.ppg => hPi4Global.UUID_SERV_PPG,
        LiveSignal.gsr => hPi4Global.UUID_ECG_SERVICE,
      };

  String get characteristic => switch (this) {
        LiveSignal.ecg => hPi4Global.UUID_ECG_CHAR,
        LiveSignal.ppg => hPi4Global.UUID_CHAR_PPG,
        LiveSignal.gsr => hPi4Global.UUID_GSR_CHAR,
      };

  String get caption => switch (this) {
        LiveSignal.ecg => 'LEAD I · 128 SPS',
        LiveSignal.ppg => 'PPG · 25 SPS',
        LiveSignal.gsr => 'GSR · 32 SPS',
      };

  /// The watch only produces this signal during an on-device spot check.
  ///
  /// ECG and GSR share the MAX30001 front end, and the firmware only queues its
  /// samples while `get_ecg_active() || get_gsr_active()` — both set by the
  /// Start button on the watch's own screen. Wrist PPG, by contrast, runs
  /// continuously. Subscribing is therefore not enough for ECG/GSR, and an idle
  /// trace is normal rather than a fault.
  bool get watchGated => switch (this) {
        LiveSignal.ecg => true,
        LiveSignal.gsr => true,
        LiveSignal.ppg => false,
      };

  /// Decode a notification payload into samples. Copy into a fresh, offset-0
  /// buffer first: universal_ble hands back views into a larger buffer, so
  /// reinterpreting `value.buffer` directly would be misaligned.
  List<double> decode(Uint8List value) {
    final bytes = Uint8List.fromList(value);
    return switch (this) {
      LiveSignal.ecg =>
        bytes.buffer.asInt32List().map((e) => e.toDouble()).toList(),
      LiveSignal.ppg =>
        bytes.buffer.asUint32List().map((e) => e.toDouble()).toList(),
      LiveSignal.gsr =>
        bytes.buffer.asInt32List().map((e) => e.toDouble()).toList(),
    };
  }
}

class _ScrLiveState extends State<ScrLive> with WidgetsBindingObserver {
  final _cm = ConnectionManager.instance;

  DeviceInfo? _device;
  bool _resolving = true;
  String? _error;

  LiveSignal _primary = LiveSignal.ecg;

  /// Second channel, shown only on expanded layouts (4b).
  LiveSignal? _secondary;

  final _buffers = <LiveSignal, SweepBuffer>{};
  final _subs = <LiveSignal, StreamSubscription<Uint8List>>{};

  /// When each signal last delivered a sample, so the UI can distinguish
  /// "subscribed and waiting" from "streaming".
  final _lastSample = <LiveSignal, DateTime>{};

  /// Drives the "waiting for data" hint without rebuilding on every packet.
  Timer? _idleTicker;
  bool _foreground = true;
  bool _closed = false;
  bool _linkDropped = false;
  Future<void> _radioQueue = Future.value();

  bool get _watching => !_closed && widget.active && _foreground;
  bool get _canStream =>
      _watching && _cm.isConnected && !_cm.isSmpBusy &&
      _cm.deviceId == _device?.macAddress;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _cm.addListener(_onLink);
    DeviceManager.pairingRevision.addListener(_init);
    _updateTicker();
    _init();
  }

  @override
  void didUpdateWidget(covariant ScrLive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _updateTicker();
      _reconcile();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateTicker();
    _reconcile();
  }

  void _updateTicker() {
    _idleTicker?.cancel();
    _idleTicker = _watching ? Timer.periodic(const Duration(seconds: 1), (_) {
      if (_canStream && mounted) setState(() {});
    }) : null;
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _cm.removeListener(_onLink);
    DeviceManager.pairingRevision.removeListener(_init);
    _idleTicker?.cancel();
    _reconcile();
    super.dispose();
  }

  void _publishStreaming() => _cm.setStreaming(_subs.isNotEmpty);

  void _onLink() {
    if (!mounted) return;
    if (!_cm.isConnected) _linkDropped = true;
    if (_watching) setState(() {});
    _reconcile();
  }

  void _reconcile({LiveSignal? restart}) {
    _radioQueue = _radioQueue.then((_) async {
      final linkDropped = _linkDropped;
      _linkDropped = false;
      final desired = _canStream
          ? <LiveSignal>{_primary, if (_secondary case final signal?) signal}
          : <LiveSignal>{};
      for (final signal in _subs.keys.toList()) {
        if (linkDropped || !desired.contains(signal) || signal == restart) {
          await _stop(signal, disableOnWatch: !linkDropped);
        }
      }
      if (_closed) {
        for (final buffer in _buffers.values) {
          buffer.dispose();
        }
        _buffers.clear();
        return;
      }
      if (_canStream) {
        for (final signal in desired) {
          if (signal == _primary || signal == _secondary) _start(signal);
        }
      }
    });
  }

  Future<void> _init() async {
    final device = await DeviceManager.getPairedDevice();
    if (!mounted) return;
    setState(() {
      _device = device;
      _resolving = false;
    });
    _reconcile();
  }

  Future<void> _connect() async {
    final device = _device;
    if (device == null) return;
    setState(() {
      _error = null;
      _resolving = true;
    });
    try {
      await _cm.connect(device.macAddress, name: device.displayName);
      _reconcile();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  void _start(LiveSignal signal) {
    if (!_canStream || _subs.containsKey(signal)) return;
    final buffer = _buffers.putIfAbsent(signal, () => SweepBuffer());
    try {
      _subs[signal] = _cm
          .subscribe(
        signal.service,
        signal.characteristic,
        // A failed notify-enable was previously swallowed into a debugPrint,
        // leaving a connected-looking screen that could never receive a byte.
        onSubscribeError: (e) {
          if (mounted && _watching && _subs.containsKey(signal)) {
            setState(() => _error = 'Could not start ${signal.label}: $e');
          }
        },
      )
          .listen(
        (value) {
          _lastSample[signal] = DateTime.now();
          buffer.addAll(signal.decode(value));
        },
        onError: (Object e) => debugPrint('live ${signal.label}: $e'),
        cancelOnError: true,
      );
      _publishStreaming();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Subscribed, but the watch has not sent this signal for a while.
  ///
  /// ECG and GSR are **spot checks**: the firmware only queues samples while a
  /// measurement is running on the watch (`get_ecg_active() || get_gsr_active()`
  /// gates `q_ecg_sample`), and ECG additionally needs leads on. So an idle
  /// grid here is the normal resting state, not a fault — say so instead of
  /// showing an empty chart under a CONNECTED badge.
  bool _awaitingWatch(LiveSignal s) {
    if (!_cm.isConnected || !_subs.containsKey(s)) return false;
    final last = _lastSample[s];
    return last == null ||
        DateTime.now().difference(last) > const Duration(seconds: 3);
  }

  Future<void> _stop(LiveSignal signal, {required bool disableOnWatch}) async {
    await _subs.remove(signal)?.cancel();
    _lastSample.remove(signal);
    _buffers[signal]?.clear();
    if (disableOnWatch && _cm.isConnected && _cm.deviceId == _device?.macAddress) {
      await _cm.unsubscribe(signal.service, signal.characteristic).catchError((_) {});
    }
    _publishStreaming();
  }

  void _selectPrimary(LiveSignal signal) {
    final restart = signal == _primary ? signal : null;
    setState(() {
      _primary = signal;
      if (_secondary == signal) _secondary = null;
      _error = null;
    });
    _reconcile(restart: restart);
  }

  void _toggleSecondary(LiveSignal signal) {
    setState(() => _secondary = _secondary == signal ? null : signal);
    _reconcile();
  }

  @override
  Widget build(BuildContext context) {
    if (_resolving) {
      return const Center(child: CircularProgressIndicator(color: HpiColors.hr));
    }
    if (_device == null) return _noDevice();

    final expanded = Breakpoints.isExpanded(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(expanded),
            const SizedBox(height: 12),
            if (!_cm.isConnected)
              Expanded(child: _disconnected())
            else ...[
              Expanded(child: _waveformCard(_primary)),
              if (expanded && _secondary != null) ...[
                const SizedBox(height: 12),
                Expanded(child: _waveformCard(_secondary!)),
              ],
              const SizedBox(height: 12),
              _statsRow(expanded),
              if (expanded) ...[
                const SizedBox(height: 8),
                Text(
                  'Both channels share a t_ms timebase — exported CSVs align '
                  'row-for-row for correlation studies.',
                  style: HpiText.supporting,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _header(bool expanded) {
    return Row(
      children: [
        Text('Live signals', style: HpiText.screenTitle),
        const Spacer(),
        for (final s in LiveSignal.values) ...[
          _signalChip(s, expanded),
          const SizedBox(width: 6),
        ],
        HpiPill(
          label: _cm.isConnected ? 'CONNECTED' : 'OFFLINE',
          color: _cm.isConnected ? HpiColors.steps : HpiColors.muted,
        ),
      ],
    );
  }

  /// Tap selects the primary channel. On expanded layouts a long-press adds the
  /// signal as the stacked second channel (4b).
  Widget _signalChip(LiveSignal s, bool expanded) {
    final isPrimary = _primary == s;
    final isSecondary = _secondary == s;
    final active = isPrimary || isSecondary;
    return GestureDetector(
      onTap: () => _selectPrimary(s),
      onLongPress: expanded && !isPrimary ? () => _toggleSecondary(s) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? HpiMetricColors.tint(s.color, 0.18)
              : HpiColors.chipBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          s.label,
          style: TextStyle(
            fontFamily: 'Manrope',
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: active ? s.color : HpiColors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _waveformCard(LiveSignal s) {
    final buffer = _buffers.putIfAbsent(s, () => SweepBuffer());
    final idle = _awaitingWatch(s);
    return HpiCard(
      waveform: true,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(s.label,
                  style: HpiText.sectionLabel.copyWith(color: s.color)),
              const Spacer(),
              Text(s.caption, style: HpiText.mono.copyWith(fontSize: 9.5)),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                    child: HpiSweepWaveform(buffer: buffer, color: s.color)),
                if (idle)
                  Positioned.fill(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          s.watchGated
                              ? 'Start a ${s.label} measurement on your watch to '
                                  'stream here.\n${s.label} only runs during a '
                                  'spot check.'
                              : 'Waiting for ${s.label} data from the watch…',
                          textAlign: TextAlign.center,
                          style: HpiText.body.copyWith(
                              fontSize: 12, color: HpiColors.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsRow(bool expanded) {
    return Row(
      children: [
        // HR/RR derivation from the live trace isn't implemented — show "—"
        // rather than a fabricated number.
        const Expanded(child: HpiStatChip(value: '—', label: 'BPM')),
        const SizedBox(width: 10),
        const Expanded(child: HpiStatChip(value: '—', label: 'RR-int ms')),
        const SizedBox(width: 10),
        Expanded(
          child: HpiStatChip(
            value: _cm.isConnected ? 'ON' : 'OFF',
            label: 'Link',
            valueColor: _cm.isConnected ? HpiColors.steps : HpiColors.muted,
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: expanded ? 240 : 150,
          child: HpiFilledButton(
            label: 'Record 30 s',
            icon: Symbols.fiber_manual_record,
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'On-device recording is started from the Recordings tab.'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _disconnected() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Symbols.ecg_heart, size: 44, color: HpiColors.disabled),
          const SizedBox(height: 12),
          Text('Not streaming', style: HpiText.appBarTitle),
          const SizedBox(height: 6),
          Text('Connect to ${_device!.displayName} to see live signals.',
              style: HpiText.body.copyWith(fontSize: 12)),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!,
                textAlign: TextAlign.center,
                style: HpiText.supporting.copyWith(color: HpiColors.error)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: 220,
            child: HpiFilledButton(
              label: 'Connect',
              icon: Symbols.bluetooth,
              onPressed: _connect,
            ),
          ),
        ],
      ),
    );
  }

  Widget _noDevice() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Symbols.ecg_heart, size: 44, color: HpiColors.disabled),
          const SizedBox(height: 12),
          Text('Pair a device to stream live signals',
              style: HpiText.appBarTitle, textAlign: TextAlign.center),
          const SizedBox(height: 18),
          SizedBox(
            width: 220,
            child: HpiFilledButton(
              label: 'Scan for devices',
              icon: Symbols.search,
              onPressed: () => Navigator.of(context).pushNamed('/scan'),
            ),
          ),
        ],
      ),
    );
  }
}
