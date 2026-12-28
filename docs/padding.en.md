Русский: [padding.md](padding.md) (the Russian text is the main one; if the two differ, the Russian text is right)

# Size masking (TLS 1.3 and HTTP/2 padding)

The lengths of the first TLS records after the handshake are visible to an observer without decryption. For a tunnel they form a recognizable pattern: the first `CONNECT` request, the server's reply, the first data. Size masking varies record lengths on the wire in one of three modes (off by default):

- `off`: no padding is added (default).
- `tls`: scheme-driven TLS 1.3 record padding (RFC 8446, section 5.4), works for `CONNECT` and for `NineLives` (when `xhttp_tls_pad = true`).
- `h2`: padding of the first frames of each HTTP/2 stream via the PADDED flag (RFC 9113, section 6.1), client-only.

Official TrustTunnel has no such feature.

## TLS 1.3 record padding (`tls` mode)

In TLS 1.3 every encrypted application-data record has the layout `[payload][content type][zero padding]`. A TLS-layer callback appends a random number of zero bytes to the first records after the handshake. The outer TLS handshake (ClientHello and ServerHello) is left untouched, and the peer strips the trailing zeroes automatically after decryption.

```text
 HTTP/2 stream (CONNECT or NineLives)
        |
        v  each TLS 1.3 ApplicationData record after the handshake
 +------------------------------------------------------------------+
 | cattunnel-pad module: record class (tls / hdr) + cap/budget limit|
 +------------------------------------------------------------------+
        |  length = min(plain + pad, cap)
        v  SSL_set_record_padding_callback (BoringSSL pad1 / OpenSSL)
 +--------------------------------------------+---------------------+
 | encrypted payload + content type (1 B)     | zero padding (pad)  |
 +--------------------------------------------+---------------------+
        |
        v  on the wire: handshake unchanged, first records have
           variable length; peer strips trailing zeroes itself
```

Figure 1. TLS 1.3 record padding in `tls` mode.

### Link tags and core keys

Tags are defined in `plugins/vpn_plugin/lib/domain/deep_link_payload_codec.dart` (`0x72`-`0x74`) and `configuration_codec.dart`; defaults are omitted from links.

| Setting | Core key | `tt://` tag | Format and default |
|---|---|---|---|
| Padding mode | `pad_mode` | `0x72` | 1 byte: `0` (`off`), `1` (`tls`), `2` (`h2`); default `off` |
| Padding scheme | `pad_scheme` | `0x73` | UTF-8, 1..256 chars; empty = unified padding off |
| NineLives TLS padding | `xhttp_tls_pad` | `0x74` | 1 byte (`0x01` = on); default off |

### Scheme format

A scheme is a semicolon-separated `key=value` string:

```text
v=1;tls=min-max/count;hdr=min-max/count;cap=16384;sbuf=8192;buf=65536
```

- `v=1`: scheme format version.
- `tls=min-max/count`: padding for records carrying nested TLS handshakes (`min` to `max` bytes on the first `count` records per session).
- `hdr=min-max/count`: padding for records carrying HTTP/2 headers (such as a `CONNECT 200` response).
- `cap`: maximum TLS plaintext record size after the handshake (bytes, up to `16384`).
- `sbuf`: per-stream padding byte budget.
- `buf`: per-session padding byte budget.

**CatWhiskers** preset:

```text
v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144
```

The `ctrl` rule (control frames) is accepted by the parser, but is not recommended: `ctrl=.../*` degrades traffic shape in measurements (KS 0.68 vs 0.21), and the app displays a warning. The `data` rule does not trigger a warning. The server `auto` generator emits a random scheme in a narrow corridor around CatWhiskers (`tls`, `hdr`, `data` with `*`, without `ctrl`).

In `h2` mode the scheme uses only `hdr` and `data` classes (along with `sbuf` and `buf`): `tls`, `ctrl`, and `cap` do not take effect in `h2` mode.

## NineLives padding (PAD 0x06, `xhttp_pad_*` fields)

In NineLives (XHTTP) transport, `PAD 0x06` frames are configured by dedicated key fields `xhttp_pad_*` (tags `0x5A`-`0x5D`), not by `pad_scheme`. Padding is off by default (`0` frames).

| Setting | Core key | `tt://` tag | Default | Bounds |
|---|---|---|---|---|
| Frames per connection | `xhttp_pad_frames` | `0x5A` | `0` | `0..64` |
| Min bytes per frame | `xhttp_pad_min_bytes` | `0x5B` | `16` | `0..1024` |
| Max bytes per frame | `xhttp_pad_max_bytes` | `0x5C` | `128` | `0..1024` (`>= min`) |
| Budget, bytes | `xhttp_pad_budget` | `0x5D` | `4096` | `0..65536` |

The client starts the `PAD 0x06` frame counter fresh for each connection inside the tunnel (not reset on transport reconnect/resume). The server applies its `xhttp_pad_*` settings per NineLives session (`sid`). These fields are editable in the app (under the `PAD` group when NineLives is enabled) and are sent to the core for client uplink traffic.

### Core requirements

The `tls` mode requires a core built with `SSL_set_record_padding_callback` support:

- Android, Windows, Linux and `x86_64` / `aarch64` / `armv7` routers use patched BoringSSL (`boring-2026-05-08-pad1`);
- `mipsel` routers use OpenSSL 4.0.2 (the callback is part of stock OpenSSL >= 1.1.1).

Building the core without record-padding support fails at compile time by default. If explicitly compiled with fallback allowed, `pad_mode = tls` logs a warning and falls back to `h2` (and disables TLS padding on NineLives).

## HTTP/2 frame padding (`h2` mode and `h2_padding_*` parameters)

The mechanism is standard: the PADDED flag of HEADERS and DATA frames (RFC 9113, section 6.1). The receiver must accept and discard the added bytes, so the server needs no setup: it works with the [CatTunnel server](https://github.com/Cattunnel/cattunnel-server) and with a plain TrustTunnel server. It applies to HTTP/2 (TCP) only. For HTTP/3 (QUIC) the setting has no effect.

```text
 CONNECT stream: frame 1   frame 2   frame 3   frame 4   frame 5 ...
 padding:        +17 B     +4 B      +52 B     none      none
                 \_ the first 2-4 frames (random), while the budget lasts _/
 on the wire: TLS record length = frame + padding
```

Figure 2. Padding of the first frames of one HTTP/2 stream. The numbers in the example are random.

The core's traffic shaper makes the decision (`traffic_shaper` in `net/src/traffic_shaper.cpp`, the callback `select_padding_callback` in `net/src/http2.cpp`):

1. For every new stream (one app connection is one `CONNECT` stream) the core picks a random number of frames between the "minimum" and the "maximum".
2. Each of these first frames gets a random number of bytes within the set limits. The pad length byte counts in that number.
3. The padding is limited by the free room in the frame, the per stream budget and the budget of the whole HTTP/2 session. When the budget is spent, frames go out without padding.

```text
 new stream -> target = random(min frames .. max frames)
 frame ready -> padded frames < target ?
                  yes: pad = random(min bytes .. max bytes)
                       pad = min(pad, room in the frame,
                                 stream budget left,
                                 session budget left)
                       send the frame with padding, frame counter + 1
                  no:  send the frame as is
```

Figure 3. The decision for each HTTP/2 frame.

Every stream starts the same way, so the first stream of a session does not differ in shape from the twentieth. The size of an HTTP/2 frame equals the size of the TLS record, so the padding changes the record length on the wire byte for byte.

Padding reduces the difference in the distribution of record lengths, but it does not make the tunnel indistinguishable from a browser: the order of records and their rhythm stay their own.

## Settings

All padding settings live in the key screen under the `PAD` group. The form shows only controls active for the selected transport and PAD mode (hidden under `HTTP/3 (QUIC)`; hidden fields keep their stored values).

The "Size masking (HTTP/2)" switch controls legacy `h2_padding_*` fields (`0x44`, `0x46`-`0x4B`). It is off by default (`0` frames). When `h2_padding_frames > 0`, it runs in any `CONNECT` mode (`off`, `tls`, and `h2` when the scheme is empty) as well as in `NineLives (XHTTP)` over the shared HTTP/2 session. Turning it on sets a maximum of 4 frames per stream; the remaining parameters appear underneath.

| Setting | Core key | `tt://` tag | App default |
|---|---|---|---|
| Frames per stream, maximum | `h2_padding_frames` (0 turns it off, up to 64) | `0x44` | 0, 4 when turned on |
| Frames per stream, minimum | `h2_padding_frames_min` (up to 64) | `0x46` | 2 |
| Count frames for every stream | `h2_padding_per_stream` | `0x47` | yes |
| Padding per frame, from bytes | `h2_padding_min_bytes` (up to 256) | `0x48` | 1 |
| Padding per frame, up to bytes | `h2_padding_max_bytes` (up to 256) | `0x49` | 64 |
| Per stream budget, bytes | `h2_padding_stream_bytes` | `0x4A` | 2048 |
| Per session budget, bytes | `h2_padding_session_bytes` | `0x4B` | 4096 |

If "count for every stream" is off, the core pads only the first frames of the whole session, not of each stream.

The core caps the budgets at 1048576. While the masking is on, the app writes all seven values into the core settings, and they replace the core defaults. If a value is missing from the core settings, the core uses its own: a minimum of 2 frames, per stream, from 1 to 64 bytes per frame, 2048 bytes per stream and 4096 per session.

A subscription can set all these values on a key (the tags above). Without a tag the app value stays. A key with the "Override subscription" switch is left alone by the subscription ([subscriptions.en.md](subscriptions.en.md)).

The router edition passes only `h2_padding_frames` to the core, and the other values come from the core defaults there.

## What else shapes the traffic

- The core adds to the `CONNECT` request the headers a browser sends with a navigation request (`accept`, `accept-encoding`, `accept-language`, `sec-ch-ua*`, `sec-fetch-*`, `upgrade-insecure-requests`, `priority`). TrustTunnel sends only `user-agent` and `proxy-authorization`. Thanks to HPACK compression the first request of a session is large and the next ones are small, as in a browser (the function `put_browser_headers`). The `user-agent` is not a browser string but the platform and the app name.
- The CatTunnel server answers `CONNECT` with the headers of an ordinary web server (`date`, `server`, `cache-control` and two random identifiers of random length), not with an empty reply of the same size every time.
- The connection pool spreads streams over 2 to 4 TLS connections and opens them with pauses: [anti-dpi.en.md](anti-dpi.en.md#connection-pool).
