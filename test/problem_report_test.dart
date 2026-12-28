import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/logging/enum/logging_security_type.dart';
import 'package:trusttunnel/common/logging/sanitizer/trust_tunnel_sensitive_data_sanitizer.dart';
import 'package:trusttunnel/feature/support/problem_report.dart';

void main() {
  test('report sanitizer cuts secrets, keeps what an admin needs', () {
    final out = ProblemReport.sanitize(
      'password = "hunter2"\n'
      'username: ivan\n'
      'key AGE-SECRET-KEY-1QQQ9Z8XWV\n'
      'link tt://abcDEF123?x=1\n'
      'sub https://sub.example.org/sub/9f8e7d6c?token=abc\n'
      'Server: Германия - vpn.example.org / 203.0.113.96:443, http2',
    );
    expect(out, isNot(contains('hunter2')));
    expect(out, isNot(contains('ivan')));
    expect(out, isNot(contains('1QQQ9Z8XWV')));
    expect(out, isNot(contains('abcDEF123')));
    expect(out, isNot(contains('9f8e7d6c')));
    expect(out, contains('https://sub.example.org/<path cut>'));
    // The domain of the server stays, the address does not: the report goes
    // to a chat, and the address of the server is not the admin's business.
    expect(out, contains('vpn.example.org'));
    expect(out, isNot(contains('203.0.113.96')));
  });

  test('report sanitizer cuts every address, v4 and v6', () {
    final out = ProblemReport.sanitize(
      'client 198.51.100.7:44300, gateway 2001:db8::1, link 2a00:1450:4009:80f::200e\n',
    );
    expect(out, isNot(contains('198.51.100.7')));
    expect(out, isNot(contains('2001:db8::1')));
    expect(out, isNot(contains('2a00:1450:4009:80f::200e')));
  });

  test('report sanitizer cuts the hardware addresses', () {
    final out = ProblemReport.sanitize('mac aa:bb:cc:dd:ee:ff, wifi 00:11:22:33:44:55\n');

    expect(out, isNot(contains('aa:bb:cc:dd:ee:ff')));
    expect(out, isNot(contains('00:11:22:33:44:55')));
  });

  test('report sanitizer cuts Authorization Bearer and Basic headers', () {
    final out = ProblemReport.sanitize(
      'Authorization: Bearer eyJhbGciOi.secret.tok\n'
      'Authorization: Basic dXNlcjpwYXNz\n'
      'Proxy-Authorization: Basic cHJveHk6c2VjcmV0\n',
    );
    expect(out, isNot(contains('eyJhbGciOi.secret.tok')));
    expect(out, isNot(contains('dXNlcjpwYXNz')));
    expect(out, isNot(contains('cHJveHk6c2VjcmV0')));
    expect(out, contains('Bearer <cut>'));
    expect(out, contains('Basic <cut>'));
  });

  test('log sanitizer always masks CatTail, P2P, token, secret, authorization keys', () {
    final out = const TrustTunnelSensitiveDataSanitizer().sanitizePayload(
      'cattail_key=ctSecret1\n'
      'cattailKey=ctSecret2\n'
      'p2p_key=p2pSecret1\n'
      'p2pKey=p2pSecret2\n'
      'token=tokSecret\n'
      'secret=secSecret\n'
      'authorization=Bearer authSecret\n',
      LoggingSecurityType.full,
    )!;
    for (final secret in [
      'ctSecret1',
      'ctSecret2',
      'p2pSecret1',
      'p2pSecret2',
      'tokSecret',
      'secSecret',
      'authSecret',
    ]) {
      expect(out, isNot(contains(secret)), reason: 'leaked $secret in: $out');
    }
  });
}
