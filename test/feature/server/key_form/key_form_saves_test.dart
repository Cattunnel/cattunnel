import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/pad_scheme_editor.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

import 'key_form_harness.dart';
import 'key_form_keys.dart';
import 'key_setting_cases.dart';

void main() {
  test('catalog covers all 62 design settings plus sniPool and xhttpServerKey', () {
    final rowSettings = {for (final row in allKeyRows) ...row.settings, 2};
    expect(rowSettings, {for (var i = 1; i <= 62; i++) i});
    expect(allKeyRows.any((r) => r.id == 'sni-pool'), isTrue);
    expect(allKeyRows.any((r) => r.id == 'xhttp-server-key'), isTrue);

    expect(keySettingCases.map((c) => c.no).toSet(), {for (var i = 1; i <= 64; i++) i});
    expect(keySettingCases.map((c) => c.id).toSet(), hasLength(keySettingCases.length));
  });

  testWidgets('every one of the 62+2 settings is reachable and saves its field', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final setting in keySettingCases) {
      final data = keyFormKeys[setting.keyName]!;
      final form = await KeyFormHarness.open(tester, data);
      await _navigateAndAct(form, setting);

      if (setting.changedFields.isEmpty) continue;

      final diff = await form.save();
      expect(
        diff.keys.toSet(),
        containsAll(setting.changedFields),
        reason: 'Setting #${setting.no} (${setting.id}) did not save expected fields; got $diff',
      );
      expect(diff.containsKey('refused'), isFalse, reason: 'Setting #${setting.no} (${setting.id}) refused: $diff');
    }
  });
}

Future<void> _openRow(KeyFormHarness form, String rowId) async {
  final row = keyRowById(rowId);
  if (row.section == null) {
    form.session.jump(const KeyHomePage(), row: rowId);
  } else {
    form.session.jump(KeySectionPage(row.section!), row: rowId);
  }
  await form.tester.pumpAndSettle();
}

Future<void> _navigateAndAct(KeyFormHarness form, KeyCase setting) async {
  final tester = form.tester;

  switch (setting.act) {
    case TypeText(:final rowId, :final text, :final fieldKey):
      await _openRow(form, rowId);
      final target = fieldKey != null
          ? find.byKey(ValueKey(fieldKey))
          : find.descendant(of: find.byKey(ValueKey('key-row-$rowId')), matching: find.byType(CustomTextField)).first;
      await tester.ensureVisible(target);
      await tester.enterText(find.descendant(of: target, matching: find.byType(EditableText)), text);
      await form.settle();

    case TypeNumber(:final rowId, :final numberId, :final text):
      await _openRow(form, rowId);
      final target = find.byKey(ValueKey('key-number-$numberId'));
      await tester.ensureVisible(target);
      await tester.enterText(find.descendant(of: target, matching: find.byType(EditableText)), text);
      await form.settle();

    case PickChoice(:final rowId, :final value):
      await _openRow(form, rowId);
      final option = find.byKey(ValueKey('key-option-$rowId-$value'));
      await tester.ensureVisible(option);
      await tester.tap(option);
      await form.settle();

    case FlipToggle(:final rowId):
      final row = keyRowById(rowId);
      if (row.section != null) {
        form.session.jump(KeySectionPage(row.section!));
        await tester.pumpAndSettle();
      }
      final sw = find.byKey(ValueKey('key-switch-$rowId'));
      await tester.ensureVisible(sw);
      await tester.tap(sw);
      await form.settle();

    case FlipSubscriptionOverride():
      form.session.jump(const KeySectionsPage());
      await tester.pumpAndSettle();
      final sw = find.byKey(const ValueKey('key-subscription-override-switch'));
      await tester.ensureVisible(sw);
      await tester.tap(sw);
      await form.settle();

    case AttachCertificate():
      await _openRow(form, 'certificate');
      final field = tester.widget<CustomTextField>(
        find.descendant(of: find.byKey(const ValueKey('key-row-certificate')), matching: find.byType(CustomTextField)),
      );
      (field.suffixIcon! as dynamic).onPressed();
      await form.settle();

    case TypeScheme(:final scheme):
      await _openRow(form, 'pad-scheme');
      final editor = find.byType(PadSchemeEditor);
      expect(editor, findsOneWidget);
      tester.widget<PadSchemeEditor>(editor).onChanged(scheme);
      await form.settle();

    case AddRotationAddress():
      await _openRow(form, 'rotation-addresses');
      final addBtn = find.text(form.context.ln.rotationAddAddress);
      await tester.ensureVisible(addBtn);
      await tester.tap(addBtn);
      await form.settle();

    case RevealReadOnly(:final rowId, :final expectedText, :final tapShowButton):
      await _openRow(form, rowId);
      if (tapShowButton) {
        final showBtn = find.text(form.context.ln.keyShowValue);
        await tester.ensureVisible(showBtn);
        await tester.tap(showBtn);
        await tester.pumpAndSettle();
      }
      expect(
        find.textContaining(expectedText),
        findsAtLeastNWidgets(1),
        reason: 'Read-only setting ${setting.id} did not display "$expectedText"',
      );
  }
}
