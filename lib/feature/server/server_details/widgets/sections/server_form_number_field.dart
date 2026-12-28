import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

/// Sentinel stored while the user has emptied a numeric field; validation
/// blocks saving until a valid integer is entered.
const int serverFormNumberNotSet = -1;

/// Numeric text field that preserves in-progress user drafts so clearing a
/// field does not snap back to the previous integer while typing.
Widget buildServerNumberField(
  BuildContext context, {
  required Map<String, String> drafts,
  required String key,
  Key? fieldKey,
  required String label,
  required int value,
  required int min,
  required int max,
  String? hint,
  required ValueChanged<int> onChanged,
}) {
  final draft = drafts[key];
  final text = draft ?? value.toString();
  final empty = text.trim().isEmpty;
  final outOfRange = value < min || value > max;

  return CustomTextField(
    key: fieldKey,
    value: text,
    label: label,
    hint: hint,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    counter: const SizedBox.shrink(),
    onChanged: (raw) {
      drafts[key] = raw;
      final parsed = int.tryParse(raw.trim());
      if (parsed == null) {
        onChanged(serverFormNumberNotSet);
        return;
      }
      drafts.remove(key);
      onChanged(parsed);
    },
    error: empty
        ? context.ln.expertNumberWrong
        : outOfRange
        ? context.ln.expertNumberOutOfRange(min, max)
        : null,
  );
}
