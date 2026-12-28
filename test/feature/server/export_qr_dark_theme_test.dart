import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_export_dialog.dart';

void main() {
  // The code has black modules, so on a dark dialog it needs its own white plate.
  testWidgets('server export QR stays readable on the dark theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme(ThemePalette.dark).data,
        localizationsDelegates: Localization.localizationDelegates,
        supportedLocales: Localization.supportedLocales,
        home: const Scaffold(body: ServerExportDialog(link: 'tt://?AAEC')),
      ),
    );
    await tester.pumpAndSettle();
    final qr = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(qr.backgroundColor, Colors.white);
  });
}
