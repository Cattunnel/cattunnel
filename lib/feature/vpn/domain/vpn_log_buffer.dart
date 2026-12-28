import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';

/// Bounded FIFO buffer for [VpnLog] entries that publishes batched snapshots
/// to a [ValueNotifier] instead of allocating and notifying on every event.
class VpnLogBuffer {
  final int limit;
  final Duration flushInterval;
  final ListQueue<VpnLog> _queue = ListQueue<VpnLog>();
  final ValueNotifier<List<VpnLog>> _notifier = ValueNotifier<List<VpnLog>>(const <VpnLog>[]);

  Timer? _flushTimer;
  bool _dirty = false;
  bool _disposed = false;

  VpnLogBuffer({
    this.limit = 500,
    this.flushInterval = const Duration(milliseconds: 150),
  }) : assert(limit > 0, 'limit must be positive');

  ValueListenable<List<VpnLog>> get listenable => _notifier;

  List<VpnLog> get value => _notifier.value;

  void add(VpnLog log) {
    if (_disposed) {
      return;
    }

    while (_queue.length >= limit) {
      _queue.removeFirst();
    }
    _queue.addLast(log);
    _dirty = true;

    if (flushInterval <= Duration.zero) {
      flush();

      return;
    }

    _flushTimer ??= Timer(flushInterval, flush);
  }

  void flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_disposed || !_dirty) {
      return;
    }
    _dirty = false;
    _notifier.value = List<VpnLog>.unmodifiable(_queue);
  }

  void clear() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _dirty = false;
    _queue.clear();
    if (!_disposed && _notifier.value.isNotEmpty) {
      _notifier.value = const <VpnLog>[];
    }
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _flushTimer?.cancel();
    _flushTimer = null;
    _notifier.dispose();
  }
}
