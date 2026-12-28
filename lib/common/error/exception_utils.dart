import 'package:flutter/services.dart';
import 'package:trusttunnel/common/error/exception_strings.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_exception_code.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_exception_code.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/error/model/presentation_code_exception.dart';
import 'package:trusttunnel/common/error/model/presentation_exception.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/error/model/presentation_field_exception.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:vpn_plugin/platform_api.g.dart';

abstract class ExceptionUtils {
  static String getBaseExceptionString(PresentationExceptionCode code, AppLocalizations ln) =>
      ExceptionStrings.getBaseExceptionString(code, ln);

  static String getFieldExceptionString(PresentationField field, AppLocalizations ln) =>
      ExceptionStrings.getFieldExceptionString(field.code, field.fieldName, ln);

  static PresentationExceptionCode toPresentationExceptionCode(PlatformErrorCode errorType) => switch (errorType) {
    PlatformErrorCode.unknown => PresentationExceptionCode.unknown,
  };

  static PresentationFieldExceptionCode toPresentationFieldExceptionCode(PlatformFieldErrorCode errorType) =>
      switch (errorType) {
        PlatformFieldErrorCode.fieldWrongValue => PresentationFieldExceptionCode.fieldWrongValue,
        PlatformFieldErrorCode.alreadyExists => PresentationFieldExceptionCode.alreadyExists,
      };

  static PresentationFieldName toPresentationFieldName(PlatformFieldName fieldName) => switch (fieldName) {
    PlatformFieldName.serverName => PresentationFieldName.serverName,
    PlatformFieldName.dnsServers => PresentationFieldName.dnsServers,
    PlatformFieldName.domain => PresentationFieldName.domain,
    PlatformFieldName.ipAddress => PresentationFieldName.ipAddress,
  };

  static PresentationException toPresentationException({required Object? exception}) {
    if (exception is! PlatformException || exception.details is! PlatformErrorResponse) {
      return const PresentationCodeException(code: PresentationExceptionCode.unknown);
    }

    final PlatformErrorResponse errorResponse = exception.details as PlatformErrorResponse;

    if (errorResponse.fieldErrors == null) {
      return PresentationCodeException(code: toPresentationExceptionCode(errorResponse.code!));
    }

    return PresentationFieldException(
      fields: errorResponse.fieldErrors!
          .cast<PlatformFieldError>()
          .map(
            (platformFieldError) => PresentationField(
              code: toPresentationFieldExceptionCode(platformFieldError.code),
              fieldName: toPresentationFieldName(platformFieldError.fieldName),
            ),
          )
          .toList(),
    );
  }
}
