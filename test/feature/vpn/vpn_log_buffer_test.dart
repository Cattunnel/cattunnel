import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_log_action.dart';
import 'package:trusttunnel/data/model/vpn_log_protocol.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_log_buffer.dart';

VpnLog _log(int id) => VpnLog(
  action: VpnLogAction.tunnel,
  protocol: VpnLogProtocol.tcp,
  timeStamp: DateTime.utc(2026, 12, 10, 0, 0, id % 60),
  source: '10.0.0.2:${1000 + id}',
  destination: '198.51.100.1:443',
  domain: 'host-$id.example',
);

void main() {
  test('never exceeds limit and keeps newest entries in FIFO order', () {
    final buffer = VpnLogBuffer(limit: 5, flushInterval: Duration.zero);
    addTearDown(buffer.dispose);

    for (var i = 0; i < 8; i++) {
      buffer.add(_log(i));
    }

    expect(buffer.value.length, 5);
    expect(buffer.value.map((e) => e.domain).toList(), [
      'host-3.example',
      'host-4.example',
      'host-5.example',
      'host-6.example',
      'host-7.example',
    ]);
  });

  test('batches bursty arrivals into a single listener notification', () async {
    final buffer = VpnLogBuffer(
      flushInterval: const Duration(milliseconds: 20),
    );
    addTearDown(buffer.dispose);

    var notifications = 0;
    buffer.listenable.addListener(() => notifications++);

    for (var i = 0; i < 650; i++) {
      buffer.add(_log(i));
    }

    expect(notifications, 0);
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(notifications, 1);
    expect(buffer.value.length, 500);
    expect(buffer.value.first.domain, 'host-150.example');
    expect(buffer.value.last.domain, 'host-649.example');
  });

  test('dispose cancels pending flush cleanly', () async {
    final buffer = VpnLogBuffer(
      limit: 10,
      flushInterval: const Duration(milliseconds: 20),
    );
    var notifications = 0;
    buffer.listenable.addListener(() => notifications++);

    buffer.add(_log(1));
    buffer.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(notifications, 0);
  });
}
