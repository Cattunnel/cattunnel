import 'dart:io';

import 'package:flutter/material.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';

/// Fixed HTTP/2 headers sent by the engine (`core/src/utils.cpp`).
List<({String name, String value})> fixedEngineHeaders({required bool isXhttp}) {
  final platform = Platform.isAndroid
      ? 'Android'
      : Platform.isIOS
      ? 'iOS'
      : Platform.isMacOS
      ? 'macOS'
      : Platform.isWindows
      ? 'Windows'
      : 'Linux';
  final mobile = Platform.isAndroid || Platform.isIOS ? '?1' : '?0';

  if (isXhttp) {
    return [
      (name: 'user-agent', value: '$platform <app>'),
      (name: 'cache-control', value: 'no-store'),
      (name: 'content-type', value: 'application/octet-stream'),
      (name: 'x-xhttp-version', value: '1'),
      (name: 'proxy-authorization', value: 'Basic ***'),
    ];
  }

  return [
    (name: 'user-agent', value: '$platform <app>'),
    (name: 'accept', value: 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8'),
    (name: 'accept-encoding', value: 'gzip, deflate, br, zstd'),
    (name: 'accept-language', value: 'ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7'),
    (name: 'sec-ch-ua', value: '"Not:A-Brand";v="8", "Chromium";v="${ConfigurationCodecKeys.engineChromeMajor}"'),
    (name: 'sec-ch-ua-mobile', value: mobile),
    (name: 'sec-ch-ua-platform', value: '"$platform"'),
    (name: 'sec-fetch-dest', value: 'document'),
    (name: 'sec-fetch-mode', value: 'navigate'),
    (name: 'sec-fetch-site', value: 'none'),
    (name: 'sec-fetch-user', value: '?1'),
    (name: 'upgrade-insecure-requests', value: '1'),
    (name: 'priority', value: 'u=0, i'),
    (name: 'proxy-authorization', value: 'Basic ***'),
  ];
}

final headersRows = [
  KeyRow(
    id: 'headers',
    section: KeySection.headers,
    settings: const {53},
    label: (ln) => ln.keySectionHeaders,
    detail: (ln) => ln.keyHeadersHonestNote,
    keywords: 'user-agent accept sec-ch-ua cache-control content-type proxy-authorization headers заголовки http',
    value: (ln, _) => ln.keySectionHeadersEngine,
    read: (data) => data.xhttpEnabled,
    hasKeyTag: (_) => false,
    source: (_) => KeyFieldSource.defaultValue,
    editor: KeyCustom(
      (context, host) {
        final theme = Theme.of(context);
        final headers = fixedEngineHeaders(isXhttp: host.view.isNineLives);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Icon(Icons.lock_outline, size: 18, color: theme.colorScheme.onSurfaceVariant),
                Expanded(
                  child: Text(
                    context.ln.keyHeadersHonestNote,
                    softWrap: true,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            for (final header in headers)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Icon(Icons.lock_outline, size: 14, color: theme.colorScheme.onSurfaceVariant),
                        Expanded(
                          child: Text(
                            header.name,
                            style: theme.textTheme.labelMedium,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      header.value,
                      softWrap: true,
                      style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
      alwaysOpen: true,
    ),
  ),
];
