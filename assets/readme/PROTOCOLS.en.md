# Protocols

The app can talk to the server in three ways. The key decides which one is on: usually the subscription sets it, by hand it changes in the server settings, «For experts» section. This page says how the ways differ and what is visible from the outside.

```
 apps on the phone
        |
 +------v-----------------------------+
 | CONNECT  or  NineLives             |  how each connection travels
 +------+-----------------------------+
        |
 +------v-----------------------------+
 | TLS (HTTPS), usually port 443      |  encryption and handshake
 +------+-----------------------------+
        |
 +------v-----------------------------+
 | CatTail (optional)                 |  hides TLS itself
 +------+-----------------------------+
        |
        v
      server
```

## CONNECT

- The usual TrustTunnel way, on by default. Every connection of an app is a separate `CONNECT` request inside one HTTPS connection to the server.
- Works with any TrustTunnel server. A CatTunnel server answers `CONNECT` with headers like the nginx web server and sends data in large blocks, as websites do.
- Everything in «How the connection works» applies to it: anti-DPI, TLS fingerprint, size masking, keepalive.

## NineLives

- Every connection of an app is carried by a pair of ordinary HTTP requests to one path (`/api/v2/` by default): `GET` brings data to the phone, `POST` takes it to the server. The destination address rides inside the request body.
- After a short break the session goes on: the app opens a new pair of requests and the server resends what did not arrive. By default the server waits up to 60 seconds for that.
- Inside, the data goes in frames with padding in both directions, so the sizes do not repeat.
- Needs a CatTunnel server with NineLives on. Not compatible with XHTTP from Xray.

```
 phone                                     server
   |== GET  /api/v2/<session> ============>|
   |<========== response: data to phone ===|
   |== POST /api/v2/<session> ============>|
   |   body: data to the server            |
```

### NineLives encryption

- If the server sent its key (it comes in the link or the subscription), the data is encrypted once more inside TLS: one-time X25519 keys, an Ed25519 server signature, AES-128-GCM. The signature is checked with the key from the link, so a middleman with a fake certificate cannot read the body.
- **A key on the server means encryption is required.** A server with a key does not accept a connection without encryption, so the app always encrypts when there is a key. This cannot be turned off: in the server settings the «NineLives encryption» row only shows the state.
- **No key on the server means TLS only.** The «NineLives encryption» row then says «Off», and only TLS protects the data, as with ordinary HTTPS.
- A handshake or decryption error never moves the session to plain data: the connection simply closes.

## CatTail

- An outer layer over TLS. On the wire there is no TLS handshake and no server name: from the first byte the stream looks like random noise.
- Every new connection goes to a random port from a list the admin sets.
- Needs a CatTail key (base64, 44 characters) from the subscription. Whoever knocks without the right key gets not a single byte back from the server.
- Works only together with CONNECT. While NineLives is on, CatTail is not used.

## Padding (size masking)

- Padding can be enabled on top of CONNECT and NineLives in the «For experts» section (off by default).
- **TLS mode** adds random bytes to the first encrypted TLS records after the handshake using a scheme; the outer handshake stays unchanged. In NineLives, TLS record padding has its own switch alongside NineLives frame padding.
- **HTTP/2 mode** pads the first frames of each HTTP/2 stream on the client side and needs no server setup.
- Usually the subscription sets the mode and scheme; change them by hand only when the server admin advises it.

## What is visible from the outside

- **CONNECT:** an HTTPS connection to port 443 with the server name in the handshake. Nothing inside is visible.
- **NineLives:** the same HTTPS connection. The `GET` and `POST` requests go inside TLS and are not visible from the outside.
- **CatTail:** a stream of random bytes to a random port, with no TLS and no server name.

Change the protocol by hand only if the server admin advises it: on its next update the subscription brings its own settings back anyway, unless the «Override subscription» switch is on.
