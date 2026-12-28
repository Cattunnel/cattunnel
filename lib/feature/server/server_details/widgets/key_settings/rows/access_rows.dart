import 'package:flutter/material.dart';
import 'package:trusttunnel/common/assets/asset_icons.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/buttons/custom_icon_button.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

final accessRows = [
  KeyRow(
    id: 'address',
    section: KeySection.access,
    settings: const {3},
    label: (ln) => ln.enterIpAddressLabel,
    detail: (ln) => ln.enterIpAddressHelper,
    keywords: 'порт хост ip port host server сервер',
    value: (ln, view) => view.data.ipAddress,
    read: (data) => data.ipAddress,
    hasKeyTag: (data) => data.ipAddress.isNotEmpty,
    errors: const [PresentationFieldName.ipAddress],
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.ipAddress,
        label: context.ln.enterIpAddressLabel,
        hint: context.ln.enterIpAddressHint,
        keyboardType: TextInputType.url,
        onChanged: (text) => host.change(ipAddress: text),
        error: host.errorOf(PresentationFieldName.ipAddress),
      ),
    ),
  ),
  KeyRow(
    id: 'domain',
    section: KeySection.access,
    settings: const {4},
    label: (ln) => ln.enterDomainLabel,
    keywords: 'сертификат certificate tls',
    value: (ln, view) => view.data.domain,
    read: (data) => data.domain,
    hasKeyTag: (data) => data.domain.isNotEmpty,
    errors: const [PresentationFieldName.domain],
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.domain,
        label: context.ln.enterDomainLabel,
        hint: context.ln.enterDomainHint,
        keyboardType: TextInputType.url,
        onChanged: (text) => host.change(domain: text),
        error: host.errorOf(PresentationFieldName.domain),
      ),
    ),
  ),
  KeyRow(
    id: 'username',
    section: KeySection.access,
    settings: const {5},
    label: (ln) => ln.username,
    keywords: 'логин login user',
    value: (ln, view) => view.data.username,
    read: (data) => data.username,
    hasKeyTag: (data) => data.username.isNotEmpty,
    errors: const [PresentationFieldName.userName],
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.username,
        label: context.ln.username,
        hint: context.ln.enterUsername,
        onChanged: (text) => host.change(username: text),
        error: host.errorOf(PresentationFieldName.userName),
      ),
    ),
  ),
  KeyRow(
    id: 'password',
    section: KeySection.access,
    settings: const {6},
    label: (ln) => ln.password,
    keywords: 'pass',
    value: (ln, view) => view.data.password.isEmpty ? ln.keyValueNone : ln.keyValueHidden,
    secret: true,
    read: (data) => data.password,
    hasKeyTag: (data) => data.password.isNotEmpty,
    errors: const [PresentationFieldName.password],
    editor: KeyCustom((context, host) => _PasswordField(host: host)),
  ),
  KeyRow(
    id: 'certificate',
    section: KeySection.access,
    settings: const {7},
    label: (ln) => ln.pemLabel,
    detail: (ln) => ln.keyCertificateDetail,
    keywords: 'сертификат certificate pem ca',
    value: (ln, view) => view.data.certificate?.name ?? ln.keyValueNone,
    read: (data) => data.certificate,
    hasKeyTag: (data) => data.certificate != null,
    errors: const [PresentationFieldName.certificate],
    editor: KeyCustom((context, host) {
      final certificate = host.view.data.certificate;

      return CustomTextField.customSuffixIcon(
        value: certificate?.name,
        label: context.ln.pemLabel,
        hint: context.ln.importHint,
        readOnly: true,
        suffixIcon: certificate != null
            ? CustomIconButton(
                icon: AssetIcons.close,
                tooltip: context.ln.keyCertificateRemove,
                onPressed: host.clearCertificate,
              )
            : CustomIconButton(
                icon: AssetIcons.attach,
                tooltip: context.ln.importHint,
                onPressed: host.pickCertificate,
              ),
        error: host.errorOf(PresentationFieldName.certificate),
      );
    }),
  ),
  KeyRow(
    id: 'tls-auth-key',
    section: KeySection.access,
    settings: const {10},
    label: (ln) => ln.tlsAuthKeyLabel,
    detail: (ln) => ln.tlsAuthKeyHelper,
    keywords: 'client random',
    value: (ln, view) => view.data.tlsAuthKey.isEmpty ? ln.keyValueNone : ln.keyValueHidden,
    secret: true,
    read: (data) => data.tlsAuthKey,
    hasKeyTag: (data) => data.tlsAuthKey.isNotEmpty,
    errors: const [PresentationFieldName.tlsAuthKey],
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.tlsAuthKey,
        hint: context.ln.tlsAuthKeyHint,
        label: context.ln.tlsAuthKeyLabel,
        counter: const SizedBox.shrink(),
        maxLength: 128,
        onChanged: (text) => host.change(tlsAuthKey: text),
        error: host.errorOf(PresentationFieldName.tlsAuthKey),
      ),
    ),
  ),
];

class _PasswordField extends StatefulWidget {
  final KeyFormHost host;

  const _PasswordField({required this.host});

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => CustomTextField.customSuffixIcon(
    value: widget.host.view.data.password,
    label: context.ln.password,
    hint: context.ln.enterPassword,
    obscureText: !_visible,
    onChanged: (text) => widget.host.change(password: text),
    suffixIcon: IconButton(
      tooltip: _visible ? context.ln.keyHideValue : context.ln.keyShowValue,
      icon: Icon(_visible ? AssetIcons.eye : AssetIcons.eyeClosed),
      onPressed: () => setState(() => _visible = !_visible),
    ),
    error: widget.host.errorOf(PresentationFieldName.password),
  );
}
