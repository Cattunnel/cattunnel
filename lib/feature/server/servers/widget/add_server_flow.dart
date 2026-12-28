import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/utils/device_issue_file.dart';
import 'package:trusttunnel/common/utils/qr_import.dart';
import 'package:trusttunnel/common/utils/subscription_share_link.dart';
import 'package:trusttunnel/data/domain/subscription_code_exchange.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/subscription_data.dart';
import 'package:trusttunnel/feature/server/chains/widgets/chain_editor_screen.dart';
import 'package:trusttunnel/feature/server/home/widgets/add_home_screen.dart';
import 'package:trusttunnel/feature/server/servers/widget/add_server_options_sheet.dart';
import 'package:trusttunnel/feature/server/servers/widget/import_link_dialog.dart';
import 'package:trusttunnel/feature/server/servers/widget/qr_scan_screen.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/subscriptions/widgets/confirm_subscription_import_dialog.dart';
import 'package:trusttunnel/feature/subscriptions/widgets/subscriptions_screen.dart';

/// Shows [AddServerOptionsSheet] and dispatches to the chosen way of adding a
/// server. [pushServerDetails] is provided by the caller so each screen keeps
/// its own server-details navigation/ScaffoldMessenger wiring; this only
/// orchestrates which entry point (manual/QR/link/file) feeds it.
Future<void> presentAddServerFlow(
  BuildContext context, {
  required Future<void> Function({ServerData? preloadedData}) pushServerDetails,
  Future<void> Function()? pushAddHome,
}) async {
  final option = await AddServerOptionsSheet.show(context);

  if (option == null || !context.mounted) {
    return;
  }

  switch (option) {
    case AddServerOption.manual:
      await pushServerDetails();
    case AddServerOption.qrCode:
      final scanned = await context.push<Object>(
        QrScanScreen(repository: context.repositoryFactory.deepLinkRepository),
      );

      if (!context.mounted) {
        return;
      }

      switch (scanned) {
        case ServerData():
          await pushServerDetails(preloadedData: scanned);
        case SubscriptionData():
          await context.push(SubscriptionsScreen(imported: scanned));

          if (context.mounted) {
            ServersScope.controllerOf(context, listen: false).fetchServers();
          }
        case QrImportSubscriptionCode(:final code, :final base):
          await _importSubscriptionCode(context, code: code, base: base);
      }
    case AddServerOption.link:
      final imported = await showDialog<Object>(
        context: context,
        builder: (_) => ImportLinkDialog(repository: context.repositoryFactory.deepLinkRepository),
      );

      if (!context.mounted) {
        return;
      }

      switch (imported) {
        case ServerData():
          await pushServerDetails(preloadedData: imported);
        case SubscriptionData():
          await context.push(SubscriptionsScreen(imported: imported));

          if (context.mounted) {
            ServersScope.controllerOf(context, listen: false).fetchServers();
          }
        case QrImportSubscriptionCode(:final code, :final base):
          await _importSubscriptionCode(context, code: code, base: base);
      }
    case AddServerOption.configFile:
      final picked = await _pickConfigFile(context);

      if (!context.mounted) {
        return;
      }

      switch (picked) {
        case ServerData():
          await pushServerDetails(preloadedData: picked);
        case QrImportSubscriptionCode(:final code, :final base):
          await _importSubscriptionCode(context, code: code, base: base);
      }
    case AddServerOption.subscription:
      await context.push(const SubscriptionsScreen());

      if (context.mounted) {
        ServersScope.controllerOf(context, listen: false).fetchServers();
      }
    case AddServerOption.chain:
      await context.push(const ChainEditorScreen());

      if (context.mounted) {
        ServersScope.controllerOf(context, listen: false).fetchServers();
      }
    case AddServerOption.home:
      if (pushAddHome != null) {
        await pushAddHome();
      } else {
        await context.push(const AddHomeScreen());
        if (context.mounted) {
          ServersScope.controllerOf(context, listen: false).fetchServers();
        }
      }
  }
}

/// Exchanges a one-time code and saves the subscription, then shows the list.
///
/// A code is already a subscription by the time the screen opens, so it must
/// not be passed as `imported`: that would open the add form again and save a
/// duplicate.
Future<void> _importSubscriptionCode(BuildContext context, {required String code, required String base}) async {
  if (!await confirmSubscriptionImport(context, base: base) || !context.mounted) {
    return;
  }

  try {
    await exchangeSubscriptionCode(
      syncService: context.dependencyFactory.subscriptionSyncService,
      repository: context.repositoryFactory.subscriptionRepository,
      code: code,
      base: base,
    );
  } on Object {
    if (context.mounted) {
      context.showInfoSnackBar(message: context.ln.subscriptionLinkFailed);
    }

    return;
  }

  if (!context.mounted) {
    return;
  }

  await context.push(const SubscriptionsScreen());

  if (context.mounted) {
    ServersScope.controllerOf(context, listen: false).fetchServers();
  }
}

/// Lets the user pick a trusttunnel_client config (.toml) or a `.cattunnel`
/// subscription issue file and parses it. `null` if cancelled or invalid.
Future<Object?> _pickConfigFile(BuildContext context) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['toml', 'conf', 'txt', 'cattunnel'],
  );
  final path = result?.files.firstOrNull?.path;

  if (path == null || !context.mounted) {
    return null;
  }

  try {
    final file = File(path);
    if (path.toLowerCase().endsWith('.cattunnel')) {
      if (await file.length() > 64 * 1024) {
        throw const FormatException('too large');
      }
      final issue = await DeviceIssueFile.tryParse(await file.readAsString());
      if (issue == null) {
        throw const FormatException('invalid issue file');
      }
      final bases = issue.base
          .where(
            (base) =>
                SubscriptionShareLink.tryDecodeCode(
                  Uri(
                    scheme: 'cattunnel',
                    host: 'subscription',
                    queryParameters: {'code': issue.code, 'base': base},
                  ).toString(),
                ) !=
                null,
          )
          .toList();
      if (bases.isEmpty) {
        throw const FormatException('missing https base');
      }

      return QrImportSubscriptionCode(code: issue.code, base: bases.first);
    }

    // A config with the Russian lists is ~150 KiB; anything much bigger isn't one.
    if (await file.length() > 2 * 1024 * 1024) {
      throw const FormatException('too large');
    }
    final config = await file.readAsString();

    if (!context.mounted) {
      return null;
    }

    return context.repositoryFactory.deepLinkRepository.parseDataFromConfig(config: config);
  } on Object {
    if (context.mounted) {
      context.showInfoSnackBar(message: context.ln.importConfigFileInvalidError);
    }

    return null;
  }
}
