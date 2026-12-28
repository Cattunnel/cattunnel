import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';

/// Structured editor for unified PAD scheme (tag 0x73).
///
/// Parses and builds the canonical `v=1;...` string via [PadScheme], shows
/// per-rule and per-limit validation errors next to each field, preserves
/// hidden rules when [h2Only] is true, and offers a read-only summary plus a
/// "Paste string" dialog for experts.
class PadSchemeEditor extends StatefulWidget {
  final String rawScheme;
  final bool h2Only;
  final bool warnEmptyTls;
  final ValueChanged<String> onChanged;
  final String? externalError;

  const PadSchemeEditor({
    super.key,
    required this.rawScheme,
    required this.h2Only,
    this.warnEmptyTls = false,
    required this.onChanged,
    this.externalError,
  });

  @override
  State<PadSchemeEditor> createState() => _PadSchemeEditorState();
}

class _PadSchemeEditorState extends State<PadSchemeEditor> {
  final Map<String, String> _drafts = {};
  late PadScheme _scheme;
  PadSchemeError? _parseError;

  @override
  void initState() {
    super.initState();
    _syncFromRaw(widget.rawScheme);
  }

  @override
  void didUpdateWidget(covariant PadSchemeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawScheme != widget.rawScheme) {
      _syncFromRaw(widget.rawScheme);
    }
  }

  void _syncFromRaw(String raw) {
    final parsed = PadScheme.parse(raw);
    _scheme = parsed.scheme ?? PadScheme.off;
    _parseError = parsed.error;
  }

  void _emit(PadScheme next) {
    setState(() {
      _scheme = next;
      _parseError = next.validate();
    });
    final nextStr = _parseError == null ? next.toCanonicalString() : next.toDraftString();
    widget.onChanged(nextStr);
  }

  static PadClassRule _defaultRuleFor(PadClassKind kind) => switch (kind) {
    PadClassKind.tls => const PadClassRule(minBytes: 64, maxBytes: 320, count: 8),
    PadClassKind.hdr => const PadClassRule(minBytes: 16, maxBytes: 96, count: 2),
    PadClassKind.ctrl => const PadClassRule(minBytes: 16, maxBytes: 64, count: 4),
    PadClassKind.data => const PadClassRule(minBytes: 16, maxBytes: 128, count: 4),
  };

  void _toggleRule(PadClassKind kind, bool enabled) {
    final nextRule = enabled ? _defaultRuleFor(kind) : PadClassRule.off;
    var next = _scheme.withRule(kind, nextRule);
    if (enabled && next.sessionBudget == 0) {
      next = next.copyWith(sessionBudget: 65536);
    }
    _clearRuleDrafts(kind);
    _emit(next);
  }

  void _clearRuleDrafts(PadClassKind kind) {
    _drafts.remove('${kind.key}_min');
    _drafts.remove('${kind.key}_max');
    _drafts.remove('${kind.key}_count');
    _drafts.remove('${kind.key}_prob');
  }

  String _classLabel(BuildContext context, PadClassKind kind) => switch (kind) {
    PadClassKind.tls => context.ln.padRuleTlsLabel,
    PadClassKind.hdr => context.ln.padRuleHdrLabel,
    PadClassKind.ctrl => context.ln.padRuleCtrlLabel,
    PadClassKind.data => context.ln.padRuleDataLabel,
  };

  String? _ruleErrorText(BuildContext context, PadClassKind kind, PadClassRule rule) {
    if (rule.isExplicitOff) return null;
    if (rule.minBytes > rule.maxBytes) return context.ln.padSchemeErrorInverted;
    if (rule.minBytes == rule.maxBytes && rule.minBytes > 0) return context.ln.padSchemeErrorConstant;
    if (rule.minBytes < 0 || rule.maxBytes > kind.maxBytes) {
      return context.ln.padSchemeErrorRange(0, kind.maxBytes);
    }
    if (!rule.isWildcard && (rule.count < 1 || rule.count > kind.maxCount)) {
      return context.ln.padSchemeErrorRange(1, kind.maxCount);
    }
    if (rule.probPct < 1 || rule.probPct > 100) {
      return context.ln.padSchemeErrorRange(1, 100);
    }
    return null;
  }

  Future<void> _openPasteDialog(BuildContext context) async {
    var input = widget.rawScheme;
    final applied = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final parsed = PadScheme.parse(input);
          final errorText = parsed.isValid ? null : _errorMessage(dialogContext, parsed.error!);
          return AlertDialog(
            key: const ValueKey('pad-scheme-paste-dialog'),
            title: Text(dialogContext.ln.padSchemePasteTitle),
            content: SizedBox(
              width: 360,
              child: CustomTextField(
                key: const ValueKey('pad-scheme-paste-input'),
                value: input,
                label: dialogContext.ln.keyPadSchemeLabel,
                hint: dialogContext.ln.keyPadSchemeHint,
                minLines: 2,
                maxLines: 4,
                error: errorText,
                onChanged: (val) => setDialogState(() => input = val.trim()),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(dialogContext.ln.cancel),
              ),
              FilledButton(
                key: const ValueKey('pad-scheme-paste-apply'),
                onPressed: parsed.isValid
                    ? () => Navigator.of(dialogContext).pop(parsed.scheme!.toCanonicalString())
                    : null,
                child: Text(dialogContext.ln.padSchemeApplyButton),
              ),
            ],
          );
        },
      ),
    );
    if (applied != null) {
      _drafts.clear();
      _syncFromRaw(applied);
      widget.onChanged(applied);
    }
  }

  String _errorMessage(BuildContext context, PadSchemeError error) => switch (error.kind) {
    PadSchemeErrorKind.constantPaddingForbidden => context.ln.padSchemeErrorConstant,
    PadSchemeErrorKind.invertedRange => context.ln.padSchemeErrorInverted,
    _ => context.ln.padSchemeInvalidError,
  };

  Widget _intInput(
    BuildContext context, {
    required String draftKey,
    required Key fieldKey,
    required String label,
    required int value,
    required ValueChanged<int> onValidValue,
    bool readOnly = false,
    String? overrideText,
    String? error,
  }) {
    final text = overrideText ?? _drafts[draftKey] ?? value.toString();
    return CustomTextField(
      key: fieldKey,
      value: text,
      label: label,
      readOnly: readOnly,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      counter: const SizedBox.shrink(),
      error: error,
      onChanged: (raw) {
        if (readOnly) return;
        _drafts[draftKey] = raw;
        final parsed = int.tryParse(raw.trim());
        if (parsed == null) {
          setState(() {});
          return;
        }
        _drafts.remove(draftKey);
        onValidValue(parsed);
      },
    );
  }

  Widget _buildRuleBlock(BuildContext context, PadClassKind kind) {
    final theme = Theme.of(context);
    final rule = _scheme.ruleFor(kind);
    final active = !rule.isExplicitOff;
    final error = _ruleErrorText(context, kind, rule);

    return Container(
      key: ValueKey('pad-rule-${kind.key}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: error != null
              ? theme.colorScheme.error
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _classLabel(context, kind),
                  style: theme.textTheme.labelMedium,
                ),
              ),
              Switch(
                key: ValueKey('pad-rule-${kind.key}-toggle'),
                value: active,
                onChanged: (on) => _toggleRule(kind, on),
              ),
            ],
          ),
          if (active) ...[
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: _intInput(
                    context,
                    draftKey: '${kind.key}_min',
                    fieldKey: ValueKey('pad-rule-${kind.key}-min'),
                    label: context.ln.padRuleMinLabel,
                    value: rule.minBytes,
                    onValidValue: (v) => _emit(_scheme.withRule(kind, rule.copyWith(minBytes: v))),
                  ),
                ),
                Expanded(
                  child: _intInput(
                    context,
                    draftKey: '${kind.key}_max',
                    fieldKey: ValueKey('pad-rule-${kind.key}-max'),
                    label: context.ln.padRuleMaxLabel,
                    value: rule.maxBytes,
                    onValidValue: (v) => _emit(_scheme.withRule(kind, rule.copyWith(maxBytes: v))),
                  ),
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: _intInput(
                    context,
                    draftKey: '${kind.key}_count',
                    fieldKey: ValueKey('pad-rule-${kind.key}-count'),
                    label: context.ln.padRuleCountLabel,
                    value: rule.isWildcard ? 0 : rule.count,
                    readOnly: rule.isWildcard,
                    overrideText: rule.isWildcard ? '*' : null,
                    onValidValue: (v) => _emit(_scheme.withRule(kind, rule.copyWith(count: v))),
                  ),
                ),
                InkWell(
                  onTap: () {
                    _drafts.remove('${kind.key}_count');
                    final nextCount = rule.isWildcard ? _defaultRuleFor(kind).count : PadClassRule.countWildcard;
                    _emit(_scheme.withRule(kind, rule.copyWith(count: nextCount)));
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        key: ValueKey('pad-rule-${kind.key}-all'),
                        value: rule.isWildcard,
                        onChanged: (checked) {
                          _drafts.remove('${kind.key}_count');
                          final nextCount =
                              checked == true ? PadClassRule.countWildcard : _defaultRuleFor(kind).count;
                          _emit(_scheme.withRule(kind, rule.copyWith(count: nextCount)));
                        },
                      ),
                      Text(context.ln.padRuleAllLabel, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                Expanded(
                  child: _intInput(
                    context,
                    draftKey: '${kind.key}_prob',
                    fieldKey: ValueKey('pad-rule-${kind.key}-prob'),
                    label: context.ln.padRuleProbLabel,
                    value: rule.probPct,
                    onValidValue: (v) => _emit(_scheme.withRule(kind, rule.copyWith(probPct: v))),
                  ),
                ),
              ],
            ),
            if (error != null)
              Text(
                error,
                key: ValueKey('pad-rule-${kind.key}-error'),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visibleClasses = widget.h2Only
        ? const [PadClassKind.hdr, PadClassKind.data]
        : PadClassKind.values;
    final capError = _scheme.cap != 0 &&
            (_scheme.cap < PadScheme.minRecordCap || _scheme.cap > PadScheme.maxRecordCap)
        ? context.ln.padSchemeErrorCapRange(PadScheme.minRecordCap, PadScheme.maxRecordCap)
        : null;
    final sbufError = _scheme.streamBudget < 0 || _scheme.streamBudget > PadScheme.maxStreamBudget
        ? context.ln.padSchemeErrorRange(0, PadScheme.maxStreamBudget)
        : null;
    final bufError = _scheme.sessionBudget < 0 || _scheme.sessionBudget > PadScheme.maxSessionBudget
        ? context.ln.padSchemeErrorRange(0, PadScheme.maxSessionBudget)
        : null;

    final trimmedScheme = widget.rawScheme.trim();
    final displaySummary = trimmedScheme.isEmpty ? context.ln.padSchemeEmpty : trimmedScheme;
    final presetLabel = trimmedScheme.isEmpty
        ? null
        : PadScheme.isCatWhiskers(trimmedScheme)
            ? context.ln.padSchemePresetCatWhiskers
            : context.ln.padSchemePresetCustom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (widget.h2Only)
          Text(
            context.ln.keyPadSchemeH2OnlyHint,
            style: context.textTheme.bodySmall?.copyWith(color: context.colors.neutralDark),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              if (presetLabel != null)
                Text(
                  presetLabel,
                  key: const ValueKey('pad-scheme-preset-label'),
                  style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurface),
                ),
              Text(
                context.ln.padSchemeSummaryLabel,
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              Text(
                displaySummary,
                key: const ValueKey('pad-scheme-summary'),
                style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('pad-scheme-paste-button'),
              onPressed: () => _openPasteDialog(context),
              icon: const Icon(Icons.content_paste_rounded, size: 16),
              label: Text(context.ln.padSchemePasteButton),
            ),
            if (widget.rawScheme.trim().isNotEmpty)
              TextButton(
                key: const ValueKey('pad-scheme-clear-button'),
                onPressed: () {
                  _drafts.clear();
                  _emit(PadScheme.off);
                },
                child: Text(context.ln.padSchemeClearButton),
              ),
          ],
        ),
        if (widget.warnEmptyTls && trimmedScheme.isEmpty)
          Row(
            key: const Key('pad_scheme_tls_empty_warning'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: theme.colorScheme.tertiary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.ln.keyPadSchemeTlsEmptyWarning,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.tertiary),
                ),
              ),
            ],
          ),
        if (_parseError != null && _parseError!.field == null)
          Text(
            _errorMessage(context, _parseError!),
            key: const ValueKey('pad-scheme-parse-error'),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        for (final kind in visibleClasses) _buildRuleBlock(context, kind),
        if (!widget.h2Only)
          _intInput(
            context,
            draftKey: 'cap',
            fieldKey: const ValueKey('pad-scheme-cap'),
            label: context.ln.padSchemeCapLabel,
            value: _scheme.cap,
            error: capError,
            onValidValue: (v) => _emit(_scheme.copyWith(cap: v)),
          ),
        _intInput(
          context,
          draftKey: 'sbuf',
          fieldKey: const ValueKey('pad-scheme-sbuf'),
          label: context.ln.padSchemeSbufLabel,
          value: _scheme.streamBudget,
          error: sbufError,
          onValidValue: (v) => _emit(_scheme.copyWith(streamBudget: v)),
        ),
        _intInput(
          context,
          draftKey: 'buf',
          fieldKey: const ValueKey('pad-scheme-buf'),
          label: context.ln.padSchemeBufLabel,
          value: _scheme.sessionBudget,
          error: bufError,
          onValidValue: (v) => _emit(_scheme.copyWith(sessionBudget: v)),
        ),
        if (widget.externalError case final extError?)
          Text(
            extError,
            key: const ValueKey('pad-scheme-external-error'),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
      ],
    );
  }
}
