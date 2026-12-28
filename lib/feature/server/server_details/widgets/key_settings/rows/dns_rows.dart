import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

final dnsRows = [
  KeyRow(
    id: 'dns',
    section: KeySection.dns,
    settings: const {55},
    label: (ln) => ln.keyDnsLabel,
    detail: (ln) => ln.enterDnsServerHelper,
    keywords: 'dns doh dot',
    value: (ln, view) => view.data.dnsServers.isEmpty ? ln.keyValueDefault : view.data.dnsServers.join(', '),
    read: (data) => data.dnsServers,
    hasKeyTag: (data) => data.dnsServers.isNotEmpty,
    errors: const [PresentationFieldName.dnsServers],
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.dnsServers.join('\n'),
        hint: context.ln.enterDnsServerHint,
        label: context.ln.enterDnsServerLabel,
        minLines: 1,
        maxLines: 4,
        onChanged: (text) => host.change(dnsServers: text.trim().split('\n')),
        error: host.errorOf(PresentationFieldName.dnsServers),
      ),
    ),
  ),
  KeyRow(
    id: 'ipv6',
    section: KeySection.dns,
    settings: const {56},
    label: (ln) => ln.ipv6Label,
    value: (ln, view) => onOff(ln, view.data.ipv6),
    read: (data) => data.ipv6,
    hasKeyTag: (data) => !data.ipv6,
    editor: KeyToggle(
      read: (data) => data.ipv6,
      write: (host, value) async => host.change(enableIpv6: value),
    ),
  ),
];
