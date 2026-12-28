import 'package:trusttunnel/common/error/model/enum/presentation_exception_code.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_exception_code.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';

abstract class ExceptionStrings {
  static String getBaseExceptionString(PresentationExceptionCode code, AppLocalizations ln) => switch (code) {
    PresentationExceptionCode.unknown => ln.unknownError,
    PresentationExceptionCode.notFound => throw UnimplementedError('Text for not found error is not implemented'),
  };

  static String getFieldExceptionString(
    PresentationFieldExceptionCode code,
    PresentationFieldName fieldName,
    AppLocalizations ln,
  ) => switch (code) {
    PresentationFieldExceptionCode.alreadyExists
        when (fieldName == PresentationFieldName.serverName || fieldName == PresentationFieldName.profileName) =>
      ln.nameAlreadyExistError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.ipAddress =>
      ln.ipAddressWrongFieldError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.domain =>
      ln.domainWrongFieldError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.sni =>
      ln.customSniWrongFieldError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.dnsServers =>
      ln.dnsServersWrongFieldError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.antiDpiDesync =>
      ln.antiDpiDesyncWrongFieldError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.rotationAddresses =>
      ln.rotationAddressError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.rotationTerm =>
      ln.rotationTermError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.cattail => ln.cattailWrong,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.padScheme =>
      ln.padSchemeInvalidError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.expertSettings =>
      ln.expertSettingsWrong,
    PresentationFieldExceptionCode.outOfBounds when fieldName == PresentationFieldName.expertSettings =>
      ln.expertSettingsWrong,
    PresentationFieldExceptionCode.fieldRequired when fieldName == PresentationFieldName.antiDpiDesync =>
      ln.antiDpiDesyncRequired,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.url => ln.urlWrongFieldError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.clientRandom =>
      ln.tlsWrongFieldError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.clientRandomMask =>
      ln.tlsWrongMaskError,
    PresentationFieldExceptionCode.fieldWrongValue when fieldName == PresentationFieldName.clientRandomValue =>
      ln.tlsWrongValueError,
    PresentationFieldExceptionCode.fieldRequired
        when fieldName == PresentationFieldName.userName ||
            fieldName == PresentationFieldName.ipAddress ||
            fieldName == PresentationFieldName.domain ||
            fieldName == PresentationFieldName.dnsServers ||
            fieldName == PresentationFieldName.password ||
            fieldName == PresentationFieldName.serverName ||
            fieldName == PresentationFieldName.profileName ||
            fieldName == PresentationFieldName.rule ||
            fieldName == PresentationFieldName.url =>
      ln.pleaseFillField,
    PresentationFieldExceptionCode.outOfBounds when fieldName == PresentationFieldName.clientRandom =>
      ln.tlsOutOfBoundsError,
    _ => throw Exception('Localization missed: code = $code fieldName = $fieldName'),
  };
}
