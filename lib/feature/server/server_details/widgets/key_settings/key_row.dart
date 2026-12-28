import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope_controller.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/sections/server_form_number_field.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

typedef KeyLabel = String Function(AppLocalizations ln);

String onOff(AppLocalizations ln, bool on) => on ? ln.keyValueOn : ln.keyValueOff;

/// What the rows read: the edited key, the key as it was opened, the profiles.
@immutable
class KeyView {
  final ServerData data;
  final ServerData initial;
  final List<RoutingProfile> profiles;
  final bool padCustomPicked;
  final bool isP2p;

  const KeyView({
    required this.data,
    required this.initial,
    this.profiles = const [],
    this.padCustomPicked = false,
    this.isP2p = false,
  });

  KeyMethod get method => KeyMethod.of(data);

  bool get isNineLives => method == KeyMethod.nineLives;

  TransportTuning get tuning => data.transportTuning;

  bool get fromSubscription => data.subscriptionId != null;

  /// The same view before the edits, for «было ...».
  KeyView get before => KeyView(data: initial, initial: initial, profiles: profiles, isP2p: isP2p);
}

/// What the editors may do to the form around them.
abstract interface class KeyFormHost {
  KeyView get view;

  KeyFormSession get session;

  DataChangedCallback get change;

  String? errorOf(PresentationFieldName name);

  /// The key follows its subscription, so changing it is a question first.
  bool get asksOverride;

  /// Asks when [asksOverride]. False: the person said no, change nothing.
  Future<bool> confirmOverride();

  void pickCertificate();

  void clearCertificate();

  void restoreCertificate();
}

/// One setting (or a from-to pair) of the key form: where it lives, what it
/// says when folded, and how it is edited.
@immutable
class KeyRow {
  final String id;

  /// Null for the rows that live on the first screen only.
  final KeySection? section;
  final bool onHome;

  /// Numbers from the settings table of the 1.6 design, all of them covered.
  final Set<int> settings;
  final KeyLabel label;
  final KeyLabel? detail;

  /// One line under the label on the first screen.
  final KeyLabel? hint;

  /// Words people search by that the label does not have.
  final String keywords;
  final String Function(AppLocalizations ln, KeyView view) value;

  /// The value must not be shown, not even as «было ...».
  final bool secret;

  /// Why the setting does nothing now. The row stays, grey, with this text.
  final String? Function(AppLocalizations ln, KeyView view)? block;

  /// The part of the key this row edits, compared with the opened key.
  final Object? Function(ServerData data) read;
  final bool Function(ServerData data) hasKeyTag;
  final KeyFieldSource Function(KeyView view)? source;

  /// Limit that came with the key, in words.
  final String? Function(AppLocalizations ln, KeyView view)? limit;
  final List<PresentationFieldName> errors;
  final String? Function(AppLocalizations ln, KeyView view)? liveError;
  final KeyEditor editor;

  const KeyRow({
    required this.id,
    required this.section,
    required this.settings,
    required this.label,
    required this.value,
    required this.read,
    required this.hasKeyTag,
    required this.editor,
    this.onHome = false,
    this.detail,
    this.hint,
    this.keywords = '',
    this.secret = false,
    this.block,
    this.source,
    this.limit,
    this.errors = const [],
    this.liveError,
  });

  bool isChanged(KeyView view) => !const DeepCollectionEquality().equals(read(view.data), read(view.initial));

  KeyFieldSource sourceOf(KeyView view) =>
      source?.call(view) ??
      KeyFieldSource.resolve(
        hasKeyTag: hasKeyTag(view.data),
        fromSubscription: view.fromSubscription,
        aboveSubscription: view.data.subscriptionOverride,
        userOverride: isChanged(view),
      );

  /// What is wrong with the value, as far as the form can tell without saving.
  String? problem(AppLocalizations ln, KeyView view) =>
      liveError?.call(ln, view) ??
      switch (editor) {
        KeyNumbers(:final numbers, :final checked) when checked(view) =>
          numbers.map((n) => n.problem(ln, view)).nonNulls.firstOrNull,
        _ => null,
      };

  /// A wrong value stops the save, so its row stays editable whatever the method.
  String? blockedBy(AppLocalizations ln, KeyView view) => problem(ln, view) == null ? block?.call(ln, view) : null;
}

sealed class KeyEditor {
  const KeyEditor();
}

/// A switch in the row itself.
class KeyToggle extends KeyEditor {
  final bool Function(ServerData data) read;
  final Future<void> Function(KeyFormHost host, bool value) write;

  const KeyToggle({required this.read, required this.write});
}

@immutable
class KeyOption<T extends Object> {
  final T value;
  final KeyLabel label;
  final KeyLabel? hint;

  /// The row that sets up this option, offered on the first screen.
  final String? setupRow;

  const KeyOption(this.value, this.label, {this.hint, this.setupRow});
}

class KeyChoice<T extends Object> extends KeyEditor {
  final List<KeyOption<T>> Function(KeyView view) options;
  final T Function(KeyView view) read;
  final Future<void> Function(KeyFormHost host, T value) write;

  /// A note under the options.
  final Widget Function(KeyView view)? below;

  const KeyChoice({required this.options, required this.read, required this.write, this.below});

  /// Called through the editor, where [T] is no longer known.
  Future<void> pick(KeyFormHost host, Object value) => write(host, value as T);
}

@immutable
class KeyNumber {
  final String id;
  final KeyLabel label;
  final int Function(KeyView view) read;
  final int Function(KeyView view) min;
  final int Function(KeyView view) max;

  /// The upper end of a from-to pair, for its lower end.
  final int Function(KeyView view)? notAbove;
  final KeyLabel? hint;
  final Future<void> Function(KeyFormHost host, int value) write;

  const KeyNumber({
    required this.id,
    required this.label,
    required this.read,
    required this.min,
    required this.max,
    required this.write,
    this.notAbove,
    this.hint,
  });

  String? problem(AppLocalizations ln, KeyView view) {
    final value = read(view);
    if (value == serverFormNumberNotSet) return ln.expertNumberWrong;
    if (value < min(view) || value > max(view)) return ln.expertNumberOutOfRange(min(view), max(view));
    if (notAbove case final above? when value > above(view)) return ln.keyNumberAboveMax;

    return null;
  }
}

class KeyNumbers extends KeyEditor {
  final List<KeyNumber> numbers;

  /// Whether the save looks at these numbers at all.
  final bool Function(KeyView view) checked;

  const KeyNumbers(this.numbers, {this.checked = _always});

  static bool _always(KeyView _) => true;
}

/// A text field, or anything the other editors do not cover.
class KeyCustom extends KeyEditor {
  final Widget Function(BuildContext context, KeyFormHost host) build;

  /// Shown at once, without a tap on the row.
  final bool alwaysOpen;

  const KeyCustom(this.build, {this.alwaysOpen = false});
}
