import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// Файл выдачи подписки (`.cattunnel`): одноразовый код, адреса сервера
/// подписки и зеркал, название и подпись Ed25519.
///
/// Если [publicKeyBase64] пуст, подпись проверяется ключом из поля `key`
/// внутри самого файла. Это подтверждает только целостность тела файла
/// относительно этого ключа, но не доказывает, кто создал файл. Перед любым
/// сетевым запросом приложение обязательно показывает пользователю адрес
/// сервера и ждёт подтверждения.
///
/// Внутри файла нет постоянных секретов: код одноразовый.
abstract final class DeviceIssueFile {
  static const _maxSize = 64 * 1024;
  static const _ed25519RawKeyLength = 32;
  static const _ed25519SpkiPrefix = <int>[
    0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00,
  ];
  static const _ed25519SpkiKeyLength = 44;

  /// Открытый ключ подписи сервера (base64). Не вшит в сборку до решения
  /// владельца о схеме закрепления ключа: если пуст, используется ключ из
  /// самого файла (проверка только целостности, не подлинности автора).
  static const publicKeyBase64 = '';

  /// Разобранный файл: код и адреса. `null`, если файл не наш или подпись не
  /// сходится.
  static Future<({String code, List<String> base, String name})?> tryParse(String raw) async {
    if (raw.length > _maxSize) {
      return null;
    }
    late final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      data = decoded;
    } on FormatException {
      return null;
    }

    final signature = '${data['sig'] ?? ''}';
    final key = '${data['key'] != null && '${data['key']}'.isNotEmpty ? data['key'] : publicKeyBase64}';
    final payload = '${data['payload'] ?? ''}';
    if (signature.isEmpty || key.isEmpty || payload.isEmpty) {
      return null;
    }

    final signed = _decodeBase64(payload);
    if (signed == null) {
      return null;
    }
    if (!await verify(signed, signature, key)) {
      return null;
    }

    // Данные берём из подписанного тела, а не из полей рядом: иначе кто-то
    // подменит код, не тронув подпись.
    late final Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(signed));
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      body = decoded;
    } on FormatException {
      return null;
    }

    final code = '${body['code'] ?? ''}';
    if (code.isEmpty) {
      return null;
    }
    final bases = (body['base'] as List<dynamic>? ?? []).map((b) => '$b').toList();

    return (code: code, base: bases, name: '${body['name'] ?? ''}');
  }

  /// Проверка подписи Ed25519. Принимает raw-ключ (32 байта) или DER SPKI
  /// (44 байта с префиксом `302a300506032b6570032100`).
  static Future<bool> verify(List<int> payload, String signatureBase64, String keyBase64) async {
    try {
      final rawKey = _decodePublicKey(keyBase64);
      if (rawKey == null) {
        return false;
      }
      final key = SimplePublicKey(
        rawKey,
        type: KeyPairType.ed25519,
      );
      final signature = Signature(
        base64.decode(signatureBase64),
        publicKey: key,
      );

      return await Ed25519().verify(payload, signature: signature);
    } on Object {
      return false;
    }
  }

  static List<int>? _decodePublicKey(String keyBase64) {
    final decoded = _decodeBase64(keyBase64);
    if (decoded == null) {
      return null;
    }
    if (decoded.length == _ed25519RawKeyLength) {
      return decoded;
    }
    if (decoded.length == _ed25519SpkiKeyLength) {
      for (var i = 0; i < _ed25519SpkiPrefix.length; i++) {
        if (decoded[i] != _ed25519SpkiPrefix[i]) {
          return null;
        }
      }
      return decoded.sublist(_ed25519SpkiPrefix.length);
    }
    return null;
  }

  static List<int>? _decodeBase64(String value) {
    try {
      return base64.decode(value);
    } on FormatException {
      return null;
    }
  }
}
