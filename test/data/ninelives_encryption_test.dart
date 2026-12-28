import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/data/model/server_data.dart';

ServerData _server({required String key, required bool xhttp, required bool encryption}) => ServerData.empty(
  name: 'S',
  xhttpEnabled: xhttp,
  xhttpServerKey: key,
  xhttpEncryptionEnabled: encryption,
);

void main() {
  test('the engine gets the NineLives key when XHTTP and encryption are on', () {
    expect(_server(key: 'public-key', xhttp: true, encryption: true).engineXhttpServerKey, 'public-key');
  });

  // Owner 13.12: a key on the server means encryption is required, no key
  // means TLS only. The server decides; an old "off" saved on the device
  // (1.5.9) must not strip the key, or a 1.5.10 server refuses the session.
  test('a saved "encryption off" from 1.5.9 is ignored: the key still goes to the engine', () {
    final server = _server(key: 'public-key', xhttp: true, encryption: false);

    expect(server.engineXhttpServerKey, 'public-key');
  });

  test('a server without a key never sends one', () {
    expect(_server(key: '', xhttp: true, encryption: true).engineXhttpServerKey, '');
  });

  test('the key is not sent when XHTTP itself is off', () {
    expect(_server(key: 'public-key', xhttp: false, encryption: true).engineXhttpServerKey, '');
  });
}
