import 'package:collection/collection.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

RoutingProfile? _selectedProfile(KeyView view) =>
    view.profiles.firstWhereOrNull((p) => p.id == view.data.routingProfileId) ??
    view.profiles.firstWhereOrNull((p) => p.id == RoutingProfileUtils.defaultRoutingProfileId) ??
    view.profiles.firstOrNull;

final homeOnlyRows = [
  KeyRow(
    id: 'name',
    section: null,
    onHome: true,
    settings: const {1},
    label: (ln) => ln.serverName,
    keywords: 'имя название name title',
    value: (ln, view) => view.data.name,
    read: (data) => data.name,
    hasKeyTag: (data) => data.name.isNotEmpty,
    errors: const [PresentationFieldName.serverName],
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.name,
        label: context.ln.serverName,
        hint: context.ln.serverName,
        onChanged: (text) => host.change(serverName: text),
        error: host.errorOf(PresentationFieldName.serverName),
      ),
      alwaysOpen: true,
    ),
  ),
  KeyRow(
    id: 'routing-profile',
    section: null,
    onHome: true,
    settings: const {54},
    label: (ln) => ln.keyRoutingLabel,
    hint: (ln) => ln.keyRoutingHint,
    detail: (ln) => ln.helpRoutingBody,
    keywords: 'маршрутизация routing профиль profile vpn',
    value: (ln, view) => _selectedProfile(view)?.data.name ?? ln.keyValueDefault,
    read: (data) => data.routingProfileId,
    hasKeyTag: (data) => data.routingProfileId != RoutingProfileUtils.defaultRoutingProfileId,
    editor: KeyChoice<String>(
      options: (view) => [
        for (final profile in view.profiles) KeyOption(profile.id, (_) => profile.data.name),
      ],
      read: (view) => _selectedProfile(view)?.id ?? view.data.routingProfileId,
      write: (host, id) async => host.change(routingProfileId: id),
    ),
  ),
  KeyRow(
    id: 'ru-exit',
    section: null,
    onHome: true,
    settings: const {57},
    label: (ln) => ln.serverSectionTravel,
    detail: (ln) => ln.ruExitDescription,
    keywords: 'российский выход поездки за границу travel russia ru exit',
    value: (ln, view) => onOff(ln, view.data.ruExit),
    read: (data) => data.ruExit,
    hasKeyTag: (data) => data.ruExit,
    editor: KeyToggle(
      read: (data) => data.ruExit,
      write: (host, value) async => host.change(ruExit: value),
    ),
  ),
];
