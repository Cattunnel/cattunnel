import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// The settings of the traffic shaper (the padding), the keepalive and the
/// XHTTP transport - see ServerData.h2PaddingFramesMin, ServerData.keepaliveIntervalSecs
/// and ServerData.xhttpEnabled.
class MigrationsV15 implements Migrations {
  const MigrationsV15();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const [
      'h2_padding_frames_min',
      'h2_padding_per_stream',
      'h2_padding_min_bytes',
      'h2_padding_max_bytes',
      'h2_padding_stream_bytes',
      'h2_padding_session_bytes',
      'keepalive_interval_secs',
      'keepalive_signal',
      'session_lifetime_secs',
      'xhttp_enabled',
      'xhttp_path',
    ]);
  }
}
