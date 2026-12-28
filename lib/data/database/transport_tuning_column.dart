import 'package:drift/drift.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

/// Persists a [TransportTuning] as compact JSON; `''` represents RC defaults.
class TransportTuningColumn extends TypeConverter<TransportTuning, String> {
  const TransportTuningColumn();

  @override
  TransportTuning fromSql(String fromDb) => TransportTuning.decodeJson(fromDb);

  @override
  String toSql(TransportTuning value) => value.encodeJson();
}
