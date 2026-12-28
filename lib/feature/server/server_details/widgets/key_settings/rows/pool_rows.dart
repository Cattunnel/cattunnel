import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

/// CONNECT and NineLives keep separate numbers: the rows show the ones in use.
XmuxSettings poolOf(ServerData data, TransportTuning tuning) =>
    data.xhttpEnabled ? tuning.xhttpXmux : tuning.connectXmux;

int uploadFrameOf(ServerData data, TransportTuning tuning) =>
    data.xhttpEnabled ? tuning.xhttpUploadFrame : tuning.connectUploadFrame;

XmuxSettings poolDefaultOf(ServerData data) => data.xhttpEnabled ? XmuxSettings.xhttpDefault : XmuxSettings.connectDefault;

XmuxSettings _pool(KeyView view) => poolOf(view.data, view.tuning);

XmuxSettings _limits(KeyView view) =>
    poolOf(view.data, view.data.transportLimits).normalize(isXhttp: view.data.xhttpEnabled);

int _frameLimit(KeyView view) => uploadFrameOf(view.data, view.data.transportLimits);

/// The numbers came from the key, so the shape of the traffic was not measured with them.
bool isOwnShape(ServerData data) =>
    uploadFrameOf(data, data.transportTuning) != UploadFrameBounds.defaultBytes ||
    poolOf(data, data.transportTuning) != poolDefaultOf(data);

final poolRows = [
  KeyRow(
    id: 'upload-frame',
    section: KeySection.pool,
    settings: const {43},
    label: (ln) => ln.expertUploadFrameLabel,
    detail: (ln) => ln.keyUploadFrameDetail,
    keywords: 'frame upload',
    value: (ln, view) => '${uploadFrameOf(view.data, view.tuning)}',
    block: _http3,
    read: (data) => (data.transportTuning.connectUploadFrame, data.transportTuning.xhttpUploadFrame),
    hasKeyTag: (data) => uploadFrameOf(data, data.transportLimits) != UploadFrameBounds.defaultBytes,
    source: (view) {
      final value = uploadFrameOf(view.data, view.tuning);

      return KeyFieldSource.resolve(
        hasKeyTag: _frameLimit(view) != UploadFrameBounds.defaultBytes || value != UploadFrameBounds.defaultBytes,
        fromSubscription: view.fromSubscription,
        userOverride: value != uploadFrameOf(view.data, view.initial.transportTuning) || value != _frameLimit(view),
      );
    },
    limit: (ln, view) =>
        _frameLimit(view) == UploadFrameBounds.defaultBytes ? null : ln.keyLimitFromKey('${_frameLimit(view)}'),
    editor: KeyNumbers([
      KeyNumber(
        id: 'uploadFrame',
        label: (ln) => ln.expertUploadFrameLabel,
        read: (view) => uploadFrameOf(view.data, view.tuning),
        min: (_) => UploadFrameBounds.minBytes,
        max: _frameLimit,
        write: (host, value) async => host.change(
          transportTuning: host.view.data.xhttpEnabled
              ? host.view.tuning.copyWith(xhttpUploadFrame: value)
              : host.view.tuning.copyWith(connectUploadFrame: value),
        ),
      ),
    ]),
  ),
  _poolRow(
    id: 'conns',
    settings: const {44, 45},
    label: (ln) => ln.keyPoolConnsLabel,
    keywords: 'tls xmux connections',
    part: (x) => (x.connsMin, x.connsMax),
    text: (x) => '${x.connsMin} - ${x.connsMax}',
    limit: (limits) => '${limits.connsMax}',
    numbers: [
      _number(
        id: 'XmuxConnsMin',
        label: (ln) => ln.expertXmuxConnsMinLabel,
        read: (x) => x.connsMin,
        min: (_, _) => XmuxSettings.connsMinBound,
        max: (limits) => limits.connsMax,
        notAbove: (x) => x.connsMax,
        write: (x, value) => x.copyWith(connsMin: value),
      ),
      _number(
        id: 'XmuxConnsMax',
        label: (ln) => ln.expertXmuxConnsMaxLabel,
        read: (x) => x.connsMax,
        min: (_, _) => XmuxSettings.connsMinBound,
        max: (limits) => limits.connsMax,
        write: (x, value) => x.copyWith(connsMax: value),
      ),
    ],
  ),
  _poolRow(
    id: 'streams',
    settings: const {46, 47},
    label: (ln) => ln.keyPoolStreamsLabel,
    keywords: 'xmux streams',
    part: (x) => (x.streamsMin, x.streamsMax),
    text: (x) => '${x.streamsMin} - ${x.streamsMax}',
    limit: (limits) => limits.streamsMax > 0 ? '${limits.streamsMax}' : null,
    numbers: [
      _number(
        id: 'XmuxStreamsMin',
        label: (ln) => ln.expertXmuxStreamsMinLabel,
        read: (x) => x.streamsMin,
        min: _streamsFloor,
        max: _streamsCeiling,
        notAbove: (x) => x.streamsMax,
        write: (x, value) => x.copyWith(streamsMin: value),
      ),
      _number(
        id: 'XmuxStreamsMax',
        label: (ln) => ln.expertXmuxStreamsMaxLabel,
        read: (x) => x.streamsMax,
        min: _streamsFloor,
        max: _streamsCeiling,
        write: (x, value) => x.copyWith(streamsMax: value),
      ),
    ],
  ),
  _poolRow(
    id: 'pause',
    settings: const {48, 49},
    label: (ln) => ln.keyPoolPauseLabel,
    keywords: 'handshake xmux задержка delay',
    part: (x) => (x.handshakePauseMinMs, x.handshakePauseMaxMs),
    text: (x) => '${x.handshakePauseMinMs} - ${x.handshakePauseMaxMs}',
    limit: (limits) => '${limits.handshakePauseMinMs}',
    limitIsFloor: true,
    numbers: [
      _number(
        id: 'XmuxPauseMin',
        label: (ln) => ln.expertXmuxPauseMinLabel,
        read: (x) => x.handshakePauseMinMs,
        min: (limits, _) => limits.handshakePauseMinMs,
        max: (_) => XmuxSettings.pauseMaxMsBound,
        notAbove: (x) => x.handshakePauseMaxMs,
        write: (x, value) => x.copyWith(handshakePauseMinMs: value),
      ),
      _number(
        id: 'XmuxPauseMax',
        label: (ln) => ln.expertXmuxPauseMaxLabel,
        read: (x) => x.handshakePauseMaxMs,
        min: (limits, _) => limits.handshakePauseMinMs,
        max: (_) => XmuxSettings.pauseMaxMsBound,
        write: (x, value) => x.copyWith(handshakePauseMaxMs: value),
      ),
    ],
  ),
  _poolRow(
    id: 'handshakes',
    settings: const {50},
    label: (ln) => ln.expertXmuxHandshakesPerMinLabel,
    keywords: 'handshake xmux hpm',
    part: (x) => x.handshakesPerMin,
    text: (x) => '${x.handshakesPerMin}',
    limit: (limits) => '${limits.handshakesPerMin}',
    numbers: [
      _number(
        id: 'XmuxHpm',
        label: (ln) => ln.expertXmuxHandshakesPerMinLabel,
        read: (x) => x.handshakesPerMin,
        min: (_, _) => XmuxSettings.handshakesPerMinMinBound,
        max: (limits) => limits.handshakesPerMin,
        write: (x, value) => x.copyWith(handshakesPerMin: value),
      ),
    ],
  ),
  _poolRow(
    id: 'lifetime',
    settings: const {51, 52},
    label: (ln) => ln.keyPoolLifetimeLabel,
    keywords: 'tls xmux lifetime',
    part: (x) => (x.tlsLifetimeMinSecs, x.tlsLifetimeMaxSecs),
    text: (x) => '${x.tlsLifetimeMinSecs} - ${x.tlsLifetimeMaxSecs}',
    limit: (limits) => limits.tlsLifetimeMaxSecs > 0 ? '${limits.tlsLifetimeMaxSecs}' : null,
    numbers: [
      _number(
        id: 'XmuxLifetimeMin',
        label: (ln) => ln.expertXmuxLifetimeMinLabel,
        read: (x) => x.tlsLifetimeMinSecs,
        min: _lifetimeFloor,
        max: _lifetimeCeiling,
        notAbove: (x) => x.tlsLifetimeMaxSecs,
        write: (x, value) => x.copyWith(tlsLifetimeMinSecs: value),
      ),
      _number(
        id: 'XmuxLifetimeMax',
        label: (ln) => ln.expertXmuxLifetimeMaxLabel,
        read: (x) => x.tlsLifetimeMaxSecs,
        min: _lifetimeFloor,
        max: _lifetimeCeiling,
        write: (x, value) => x.copyWith(tlsLifetimeMaxSecs: value),
      ),
    ],
  ),
];

int _streamsFloor(XmuxSettings limits, bool nineLives) =>
    nineLives && limits.streamsMax == 0 ? 0 : XmuxSettings.streamsMinBound;

int _streamsCeiling(XmuxSettings limits) =>
    limits.streamsMax > 0 ? limits.streamsMax : XmuxSettings.streamsMaxBound;

int _lifetimeFloor(XmuxSettings limits, bool _) => limits.tlsLifetimeMaxSecs > 0 ? limits.tlsLifetimeMinSecs : 0;

int _lifetimeCeiling(XmuxSettings limits) =>
    limits.tlsLifetimeMaxSecs > 0 ? limits.tlsLifetimeMaxSecs : XmuxSettings.lifetimeMaxSecsBound;

String? _http3(AppLocalizations ln, KeyView view) => view.method == KeyMethod.http3 ? ln.keyBlockHttp3 : null;

KeyRow _poolRow({
  required String id,
  required Set<int> settings,
  required KeyLabel label,
  required String keywords,
  required Object Function(XmuxSettings pool) part,
  required String Function(XmuxSettings pool) text,
  required String? Function(XmuxSettings limits) limit,
  required List<KeyNumber> numbers,
  bool limitIsFloor = false,
}) => KeyRow(
  id: id,
  section: KeySection.pool,
  settings: settings,
  label: label,
  keywords: keywords,
  value: (ln, view) => text(_pool(view)),
  block: _http3,
  read: (data) => (part(data.transportTuning.connectXmux), part(data.transportTuning.xhttpXmux)),
  hasKeyTag: (data) => part(poolOf(data, data.transportTuning)) != part(poolDefaultOf(data)),
  source: (view) => KeyFieldSource.resolve(
    hasKeyTag:
        part(_limits(view)) != part(poolDefaultOf(view.data)) || part(_pool(view)) != part(poolDefaultOf(view.data)),
    fromSubscription: view.fromSubscription,
    userOverride:
        part(_pool(view)) != part(poolOf(view.data, view.initial.transportTuning)) ||
        part(_pool(view)) != part(_limits(view)),
  ),
  limit: (ln, view) {
    final value = limit(_limits(view));
    if (value == null) return null;

    return limitIsFloor ? ln.keyFloorFromKey(value) : ln.keyLimitFromKey(value);
  },
  editor: KeyNumbers(numbers),
);

KeyNumber _number({
  required String id,
  required KeyLabel label,
  required int Function(XmuxSettings pool) read,
  required int Function(XmuxSettings limits, bool nineLives) min,
  required int Function(XmuxSettings limits) max,
  required XmuxSettings Function(XmuxSettings pool, int value) write,
  int Function(XmuxSettings pool)? notAbove,
}) => KeyNumber(
  id: id,
  label: label,
  read: (view) => read(_pool(view)),
  min: (view) => min(_limits(view), view.data.xhttpEnabled),
  max: (view) => max(_limits(view)),
  notAbove: notAbove == null ? null : (view) => notAbove(_pool(view)),
  write: (host, value) async {
    final tuning = host.view.tuning;
    host.change(
      transportTuning: host.view.data.xhttpEnabled
          ? tuning.copyWith(xhttpXmux: write(tuning.xhttpXmux, value))
          : tuning.copyWith(connectXmux: write(tuning.connectXmux, value)),
    );
  },
);
