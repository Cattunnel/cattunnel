import 'package:flutter/foundation.dart';

/// Where a key setting's active value came from.
///
/// - [defaultValue]: tag absent from the key; engine or app default applies.
/// - [key]: came from an imported or manual key.
/// - [subscription]: came from a subscription server key.
/// - [aboveSubscription]: the key no longer follows its subscription; which
///   values differ from it is not known.
/// - [user]: changed by hand.
enum KeyFieldSource {
  defaultValue,
  key,
  subscription,
  aboveSubscription,
  user
  ;

  /// Judged by the value: a key that sends a default value looks like one that sends nothing.
  static KeyFieldSource resolve({
    required bool hasKeyTag,
    bool fromSubscription = false,
    bool aboveSubscription = false,
    bool userOverride = false,
  }) {
    if (userOverride) return user;
    if (!hasKeyTag) return defaultValue;
    if (!fromSubscription) return key;

    return aboveSubscription ? KeyFieldSource.aboveSubscription : subscription;
  }
}

/// Metadata for a single key setting shown in the details dialog / legacy tiles.
@immutable
class KeyFieldMeta {
  final String label;
  final KeyFieldSource source;
  final String? detail;
  final String? allowedValues;
  final String? ownerNote;
  final bool readOnly;

  const KeyFieldMeta({
    required this.label,
    required this.source,
    this.detail,
    this.allowedValues,
    this.ownerNote,
    this.readOnly = false,
  });

  /// Determines [KeyFieldSource] from tag presence, subscription origin and user overrides.
  static KeyFieldSource resolve({
    required bool hasKeyTag,
    bool fromSubscription = false,
    bool aboveSubscription = false,
    bool userOverride = false,
  }) => KeyFieldSource.resolve(
    hasKeyTag: hasKeyTag,
    fromSubscription: fromSubscription,
    aboveSubscription: aboveSubscription,
    userOverride: userOverride,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeyFieldMeta &&
          other.label == label &&
          other.source == source &&
          other.detail == detail &&
          other.allowedValues == allowedValues &&
          other.ownerNote == ownerNote &&
          other.readOnly == readOnly;

  @override
  int get hashCode => Object.hash(label, source, detail, allowedValues, ownerNote, readOnly);
}
