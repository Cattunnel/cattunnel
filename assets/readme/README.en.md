# CatTunnel

An Android, Windows and Linux VPN client for the **TrustTunnel** protocol - a fork of the open-source TrustTunnel client (Apache-2.0 license). Mascot and helper: **Marsik** the cat.


Release installers use stable names: `cattunnel-arm64.apk`, `cattunnel-universal.apk`, `cattunnel-windows-setup.exe`, `cattunnel-linux.deb`, `cattunnel-linux.pkg.tar.zst`.


## Quick start

1. Get a subscription from the administrator of your VPN server: a link and an encryption key.
2. "Add server" → "Subscription" → paste the link and the key. Or scan a subscription QR code (see below).
3. Pick a server and tap "Connect" - or the big button with Marsik if the "Cozy" style is on.

## Servers and subscriptions

- **Ways to add a server:** manually, with a `tt://` link, by QR code, or via a subscription.
- **A subscription** is an address the app fetches your server list from. Only `https://` addresses are accepted; redirects to other addresses are refused.
- **Subscription encryption (age).** If the subscription has an `AGE-SECRET-KEY-1…` key, the server's reply is decrypted right on the phone - anyone intercepting the link on the way sees only ciphertext. Both the binary and the text ("armor") age formats are supported.
- **Auto-refresh:** once a day before connecting (waits at most 4 seconds; after a failure, no retry for an hour). Refresh manually with the button next to the subscription.
- If a subscription returns an empty list, servers are **not deleted** - that's almost always a server-side error.
- **Backup subscription addresses.** Together with the server list the server sends several addresses the subscription can be downloaded from. If the first one is unreachable (e.g. blocked by your operator), the app tries the next one by itself.
- **How the poll went.** Under the subscription you see when it was updated, through which address and how long it took: "Updated 22:31 via sub.example.org in 420 ms" or "Failed: 2 mirrors". While the update runs, it shows which address is being asked now. Tap it for the list of attempts: address, outcome (HTTP 200, an error code, timeout, no connection, TLS error, could not decrypt) and time. Only the address is kept, without the path, so the subscription token is never written. The same list goes into the log export.
- **The subscription owns its keys.** Every update writes all values from the server into the subscription's keys, "off" included. To set up a subscription key your own way, turn on "Override subscription" in its settings ("For experts") and answer a networking question. The subscription then leaves that key alone, the key is marked "Key differs from the server", and "Restore server settings" brings the server values back.
- **Device key.** The app creates its own age key once and never changes it. The private part never leaves the device (on Android it is stored under an Android Keystore key), only the public part goes to the server, and the server encrypts its reply to it. A leaked subscription link is therefore useless to another device. When a one-time link is exchanged for a subscription, the server receives the public key, the device id, the platform, the model and the system version.
- **Share a subscription:** "⋮" menu of the subscription → "Share via QR". The code is full access to your servers: show it only to your own devices and people you trust.
- **Import by QR:** "Add server" → QR code. The scanner recognizes both servers and subscriptions; you always confirm before anything is saved. "From gallery" reads a QR code from a picture, for example a screenshot.
- **One-time code.** A browser link or a QR with a one-time code is exchanged with the server for the subscription, and the subscription is downloaded right away.
- **Server export** (QR and link) and these screens are protected from screenshots and screen recording.

## Connecting

- **Quick Settings tile.** Turns the VPN on and off without opening the app - even after a manual disconnect with the app closed: it connects to the last server. The app opens only if Android hasn't allowed CatTunnel to create a VPN yet or the connection failed.
- **Tray icon (Windows, Linux).** Connect, disconnect, pick a server, open the window. The close button asks whether to minimize to tray or quit. You can remember the choice and change it in "Settings → Launch and connection → When closing the window". The VPN keeps running in the tray; "Quit" in the tray menu disconnects and exits. On Linux the icon shows in KDE, XFCE, Cinnamon, MATE and Ubuntu; plain GNOME needs the AppIndicator extension, without it closing the window asks for confirmation while VPN is active.
- **Switching to another server.** If the selected server doesn't connect for 2 minutes while the internet works, CatTunnel moves to the next server of the same subscription (never a reserve or Russian-exit key) and tries to go back after 30 minutes. Off in "Settings → Launch and connection".
- **Auto-connect on launch**, **Kill switch** (blocks traffic if the tunnel drops), **Russian services directly** (banks, government services etc. bypass the VPN; the list is editable), MTU, server check timeout - in "Settings → Launch and connection".
- **A single notification** "CatTunnel - connected to …" instead of two. A server switch starts the engine once, so the button no longer hangs on "Connecting".
- **Automatic bypass.** "Settings → Launch and connection" has two switches, both off by default. "Automatic blocking bypass: subscription keys" stays on until the end of the day. "Automatic blocking bypass: personal keys" (keys added by hand) stays on. If a subscription sets the bypass for its keys, the subscription decides. With the switch off the app tries only the plain connection.
- **Networks.** "Settings → Networks": the list of networks where the plain connection is cut today and the app turns the bypass on. A network is marked only if one of the bypass techniques then worked in the same connection: a blocked server address no longer marks the network. The network memory lasts until the end of the day. A network is recognized by its gateway and DNS, so the home Wi-Fi and the university count as two networks. You can rename a network, forget it or forget all of them, and the app then tries the plain connection again. Tap a network for details: the network type, which technique worked for each key and when it last did. A key whose subscription asks for the bypass itself does not mark the network.
- **Check network.** Also in "Networks": a basic check of your subscription servers (DNS, TCP ports, access). It runs only on the button and only with the VPN off.
- **Anti-DPI** and the other bypass settings are in the server settings, section "Censorship bypass" (each section has a "?" with an explanation). Methods: Basic, 1, 2, 3 (ByeDPI techniques), Auto (the plain connection first, then 1 → 2 → 3; a technique that worked goes first for the rest of the day, and if none worked, no technique is tried for that server and network today) and a ByeDPI-style Custom string (parts `-s`, `-o`, `-d`, `-r` and `-t`). The TLS fingerprint is there too (including "Like Chrome 157"); size masking and "Turn off QUIC" (UDP to port 443 is refused, browsers go over TCP inside the tunnel) are under "For experts". Under "For experts" there are also the number of frames and the size of the junk for size masking, and keepalive: a signal on an idle session so the tunnel is not closed. "NineLives transport" is there too: the data goes as a pair of GET and POST requests instead of CONNECT, and it works only with a server that supports it. "NineLives encryption" adds its own encryption inside TLS with the server key; turned off, only TLS protects the data. A subscription can pick all of this itself. Step by step: "Settings → How the connection works".
- **Post-quantum TLS key exchange** - in "Settings → Launch and connection", on by default, as in Chrome. Without it the ClientHello is smaller, but the fingerprint no longer matches Chrome.
- For reliability, enable "Always-on VPN" and "Block connections without VPN" for CatTunnel in Android settings.

## Split tunneling

The "Routing" tab - the "Split tunneling" window opens by itself:
- **Sites and IPs** - domains and addresses that go directly, around the VPN. Turn on "Russian services" and the Russian networks come automatically from open lists (runetfreedom, ipverse, hydraponique), refreshed about once a day.
- **Apps** - all through the VPN; the selected ones around it; or only the selected ones through it. "Auto: Russian and Chinese apps bypass the VPN" (on by default) - banks, government services, marketplaces, VK, Yandex, Chinese services and the phone maker's apps go directly; recomputed on every connect. The exception is **Yandex Browser**: it always stays in the VPN, because for many people it is the main browser (Yandex sites still go directly by domain).
- Changes apply on the next connect.
- **Windows and Linux with systemd-resolved (Ubuntu, Fedora...):** apps are split the same way, but DNS is not. The system resolves names for programs, so an excluded program looks up addresses through the tunnel's DNS: nothing leaks, but a site may hand out a server picked for the VPN's country, and with the tunnel off the program can't resolve at all. To send its DNS around the VPN too, turn on the program's own DNS ("Secure DNS" in Chrome, DoH in Firefox). On Linux without systemd-resolved an excluded program's DNS already goes around the VPN, as on Android.
- **"No internet" on the network icon.** Many phones put "!" on the VPN or say "No internet" although everything works (especially with "Russian services": Android doesn't mark a VPN with a long route list as validated). Whenever Android decides so, Marsik says it himself in a bubble on the home screen, in every style; after "Got it" a small "No internet?" chip stays there.

## Traffic statistics

"Settings → Traffic statistics" (Android, Windows, Linux): how much went through the VPN over 24 hours, 7, 30 or 90 days - by server, downloaded and uploaded, the peak hour and day, compared with the previous period. Charts: line, columns, area, ranking, shares and a heat map by hour and weekday, with a table of values below. You can set a **monthly limit** - Marsik warns when it's nearly used up.

Counted on this device only, kept for 180 days and never sent anywhere. On a phone it's the app's traffic including encryption, on a computer the tunnel's traffic while CatTunnel is open. You can turn off "Collect statistics": the limit becomes inactive and saved data is deleted after one calendar month. Turning collection back on before then keeps the data. "Clear statistics" wipes it immediately.

## Updates

- **In the app, by itself.** Shortly after launch (at most once a day) CatTunnel checks for a new version and Marsik offers it: one button downloads and installs it. Check by hand: "Settings → About → Check for updates".
- **Through the tunnel.** While the VPN is on, the subscription and the update check and download go through the protected connection (Android, Windows, Linux). The app goes to the network directly only while the VPN is off, for example on the first subscription download.
- The first time, Android asks you to let CatTunnel **install apps** - it's only needed for updates.
- **Google Play Protect** may suggest "scanning the app" because CatTunnel isn't on Google Play: tap "More details" → "Install without scanning".
- **The downloaded update file** is removed at the next start once that version is installed.
- **An update can't be swapped:** the file is checked against its checksum, and Android installs an update only with the same signature as the installed app.

## Appearance

"Settings → Appearance":
- **"Cozy" style** - a big round button with Marsik on the main screen (asleep when the VPN is off, holding a shield when it's on), with the status, session time, ping and a server card below. Tap the card to open the server list with "Test all".
- **"Minimal" style** - the familiar server list with power buttons.
- **"Y2K" style** - the early 2000s: deep navy, electric blue, chrome and a holographic Marsik. Always dark.
- **"Aero" style** - Frutiger Aero: sky, grass, glass and bubbles; morning, day, evening and night follow the phone's clock, and the scene shifts a little as you tilt the phone.
- **"City pop" style** - a living Tokyo street of the 80s: glass towers, shop signs, wet asphalt, a bay and a far shore with a viaduct. The time of day comes from the phone's clock (morning 6 to 10, day to 17, evening to 21, night to 6) and changes smoothly; it also sets the traffic: more cars in the rush hours, almost none at night. Metro trains run along the viaduct on a timetable, and the crossing has a traffic light: cars drive on green until a pedestrian at the zebra presses the button, then come yellow, red and the crossing. When the VPN comes up the signs light one by one; on a failure part of the city goes dark.
- **City pop song.** On this style's screen, left of the cat, there is a note button: it turns the app's own song on and off, and the song plays in a loop. It is off by default and the choice is remembered. The song goes quiet when the app moves to the background and takes the audio focus like any music player, so your own player pauses.
- Pick a style by swiping through preview cards.
- **Tablets.** When the shorter side of the screen is at least 600 dp, the app rotates to landscape.
- **Theme:** same as the phone, light or dark. The theme does not change the City pop scene: night comes only by the clock, and the theme only colors the buttons and labels.
- After an update the app shows "What's new" once and asks which main screen you like.

## Marsik

- **Diagnostics.** If connecting hangs for 10 seconds, Marsik checks step by step: is there a network (on Android he asks the system) → does the server answer → does the secure connection get through → does the server accept the keys and is the subscription alive. He says in one line what is wrong and offers one action: another server, try again, Wi-Fi or date settings (on Windows and Linux the system network and date settings open), message the admin. Marsik contacts only your servers and never knocks on other sites.
- **Report a problem.** A report for the admin: the last lines of the connection log and what the engine saw; passwords, keys and hardware addresses are cut out. On Windows and Linux the report is saved to the Downloads folder and copied to the clipboard.
- **Petting.** The cat button on the main screen (in both styles): stroke him to fill the bar; a full bar earns a compliment. There's a pet counter, easter eggs and purring (off by default, toggled with the speaker icon).

## Cyber security

Section "Settings → Cyber security".

- **Phone check:** the Russian Ministry certificate and other manually installed certificates, screen lock, Private DNS, USB debugging, background restrictions, IPv6 leak. Each finding has a "Fix" button.
- **Leak check:** the address your traffic leaves from through the VPN vs your real address; DNS inside the VPN; IPv6 leak. "Check in the browser" opens ipleak.net, which shows DNS and WebRTC leaks in the browser.
- **Strict server certificate check** - **on** by default. The Russian Ministry of Digital Development certificate ("Russian Trusted Root CA") is installed manually, usually for banking. If the VPN trusted it, whoever holds it could forge the server certificate and decrypt the tunnel, login and password included. While the check is on, the VPN verifies the server against Android's system certificates only, without the Ministry one. Servers with their own certificate (PEM) are verified against it alone. Turn it off only if the VPN won't connect because of it or your provider asked you to install their certificate. Turning it off takes three confirmations.
- **Panic button** (optional): long-press Marsik on the servers screen → confirm → all servers, subscriptions, keys, settings and logs are wiped and the app closes. The only way back is re-importing the subscription.
- **Disguise** (optional): home-screen icon and name become "Calculator", and so do the notification and the tile. The VPN key icon in the status bar and the app name in Android settings stay the same - it protects from a quick glance, not from checking settings.
- **App lock** (optional): fingerprint, face or phone PIN on opening and after a minute in the background. Requires a screen lock on the phone.

## Data and privacy

- **Stored on the phone:** servers, logins and passwords, subscriptions and age keys, settings. All in the app's private storage.
- **Nothing goes into backups or phone-to-phone transfers** - on a new phone the subscription is restored in a minute.
- **The connection log** (where apps connected) is kept for the current session only and wiped on every VPN disconnect and app start.
- **Logs** contain no passwords, keys or subscription addresses. They're sent anywhere only when you tap "Share".
- **No analytics, no ads.** Google ML Kit telemetry (QR scanner) is disabled.
- **Addresses the app itself uses:** your servers and subscription address; `1.1.1.1` (Cloudflare) - leak check; ipleak.net - only via the button; the download server - checking and downloading updates (its address is set at build time; the request carries nothing about you, it just fetches a file with the version number).

## Technical information

- **Version:** 1.5.10. **Android:** 8.0 and newer (minSdk 26, targetSdk 36).
- **"/S-Signed" in the version** (e.g. `1.4.0/S-Signed`) - a build signed and released **after the VirusTotal check**. First the same build with the plain version `1.4.0` is made and scanned on VirusTotal, then the signed one is built from the same code with a link to that report. The link is in "Settings → About". The report covers the "twin" without the suffix and the link: a link can't point at the file it's inside of (it changes the file's hash).
- **Builds:** `arm64` (main, nearly all phones) and universal `arm64 + armv7` (if the main one won't install).
- **Protocol:** TrustTunnel - HTTP/2 over TLS (the protocol also supports QUIC). App connections go through 2-4 TLS connections to the server, and new ones open with a pause, not in a burst. Native engine: TrustTunnelClient 1.3.0-rc.1, built by us with CatTunnel patches (see "How it differs from TrustTunnel").
- **The app is excluded from its own tunnel** - that's how the engine works; this is why diagnostics and checks work even while connecting. While the VPN is on, the app sends its own service requests (subscription, updates) into the tunnel through the engine's local password-protected proxy.
- **Server link:** `tt://?…` - base64url of a set of TLV fields (address, host name, login, password, SNI, certificate, DNS and more; format: DEEP_LINK.md of the TrustTunnel project).
- **Subscription body:** `tt://` links, one per line; with a key - encrypted with age (X25519).
- **Subscription QR link:** `cattunnel://subscription?url=…&key=…&name=…`.
- **Server certificate verification:** the server's own certificate (PEM) → only that; otherwise Android's system root certificates without "Russian Trusted Root/Sub CA"; user-installed ones only if the strict check is turned off.
- **Permissions:** internet, VPN, notifications, camera (QR scanner), biometrics (app lock), background work (VPN service), installing apps (CatTunnel updates only).
- **Licenses:** Apache-2.0 (TrustTunnel and the CatTunnel changes). The anti-DPI techniques come from ByeDPI (MIT). Purring sound - CC0 (freesound.org, recording 496275). The City pop song is the project's own composition. Full list: "Settings → About → Licenses".

## How it differs from TrustTunnel

Everything below was added in this fork; the original TrustTunnel client doesn't have it. Format: what it does → how it works → where in the code.

### Subscriptions
- **Server-list subscriptions** → the reply body is `tt://` links one per line, parsed by the same decoder as a single link; servers are matched by name within their subscription (new ones added, missing ones removed, the selected server is never removed; duplicate names in one reply - the first wins) → `lib/data/domain/subscription_sync_service.dart`, `subscription_datasource_impl.dart`, DB migrations v5/v6.
- **Subscription safeguards** → `https://` only, no redirects; an empty reply counts as an error and doesn't wipe servers; the pre-connect auto-refresh waits at most 4 s and isn't retried for an hour after a failure (so 404s don't pile up for the server's fail2ban) → same files and `servers_card.dart`.
- **age encryption** → the reply is decrypted with an X25519 key on the phone; binary and armor formats accepted. Two interoperability bugs with standard age were fixed in the `dage` package (the HKDF salt of the header MAC and the "grease" stanza format); the package is vendored → `packages/dage`, `lib/common/utils/age_armor.dart`.
- **Subscription poll** → each attempt (host without the path, outcome, time) is recorded around the unchanged mirror loop, with the same order and timeouts; the last poll is kept in `shared_preferences` and goes into the log export as `subscription_polls.log` → `subscription_poll_log.dart`, `subscription_poll_dialog.dart`.
- **The subscription owns its keys** → sync writes every value of the link, "off" included (tags 0x46-0x50 too); an "Override subscription" key is marked in the database (`servers.subscription_override`, schema 16) and is not overwritten → `subscription_datasource_impl.dart`.
- **Servers grouped by subscription**, manual refresh, **subscription QR** (`cattunnel://subscription?url&key&name`) and importing it with the scanner → `subscription_servers_group.dart`, `subscription_share_link.dart`, `qr_scan_screen.dart`.

### Connecting
- **Quick Settings tile** → connects without opening the app: through the running app's engine if there is one, otherwise a windowless Dart entry builds the config from the database exactly like the in-app button (`tile_connect.dart`); an invisible `TileConnectActivity` re-grants the VPN permission that firmwares like Samsung's drop after every stop; the app opens only without VPN permission or on failure; "is it on" is decided by our own service, not any VPN → `CatTunnelQsTileService.kt`, `TileConnector.kt`, `TileConnectActivity.kt`.
- **A single notification** → the app posts its notification under the id and channel of the native service's mandatory one, and Android replaces it in place → `vpn_connection_notifier.dart`.
- **Kill switch, auto-connect and Russian services directly are available on phones** (the original screen was macOS-only), an editable rule list, MTU, check timeout.

- **Traffic statistics** → Android: `TrafficRecorder.kt` takes the `TrafficStats` delta for the app's uid every 30 s while our VPN runs; Windows and Linux: `desktop_traffic_recorder.dart` reads the engine's TUN counters (Windows: `GetIfTable2` for the Wintun adapter, Linux: `/sys/class/net/<tun>/statistics`). One file format, hourly, 180 days; the screen mirrors the web panel's charts → `lib/feature/traffic`.
- **Tray** → Windows: native `packages/tray_manager/windows` (white icon on a dark taskbar); Linux: a StatusNotifierItem and `com.canonical.dbusmenu` menu in Dart over D-Bus, no native code (`linux_sni_tray_api.dart`); hiding to the tray - `desktop_app_window_controller.dart`.
- **Server failover** → `auto_failover_scope.dart`: listens to the live VPN state (works with the window hidden); 2 minutes without a connection while the internet works - the next key of the same subscription, one try to go back after 30 minutes.

### Updates and engine
- **Engine patches (Android)** → the engine's Kotlin part is rebuilt with patches (the native part is our own build with the anti-DPI patch, `tools/engine_native`): `0001` - per-app split (`excluded_apps` / `included_apps`); `0002` - the config reaches the service in memory, not in an Intent (with the Russian lists it exceeds 1 MB, the Binder limit); `0003` - if the app asks to start a VPN that is already running, the engine tells it the real state, so a working VPN isn't shown as broken; `0004` - on Android 13+ the Russian networks are excluded with `excludeRoute` (a few dozen routes instead of hundreds); `0005` - "Disconnect" always closes the service, even if the connection hung; `0006` - if the system refused the VPN interface (e.g. `Cannot set address`) or the start failed otherwise, the engine reports "disconnected" to the app instead of staying silent → `tools/engine_patch`.
- **In-app updates** → `latest.json` from the download server (address only via `--dart-define=UPDATE_URL`, not in the source; without it the feature is off); `build` (versionCode) is compared → the APK for the phone's ABI goes to `cache/updates/` → sha256 checked natively → the system installer through an own FileProvider → `lib/feature/updates`, `UpdateChannel.kt`, `tools/make_latest_json.sh`.
- **Connection pool** → 2-4 TLS connections to the server, 24-48 streams on each, a 2-6 s pause between handshakes and no more than three a minute; the primary connection carries 70-95% of the streams → native engine.
- **NineLives** → the XHTTP transport: a GET and POST pair instead of CONNECT, its own encryption inside TLS (X25519, a server Ed25519 signature checked with the key from the link, AES-128-GCM; a server with a key does not let you in without encryption, with no key only TLS protects the data), the session goes on after a short break, connections are replaced smoothly, PAD padding frames in both directions as the key sets → native engine, server key in the link (tag 0x51).
- **One engine version for all platforms** → the `ENGINE_VERSION` file, updated with `tools/update_engine.sh <version>` (checks the version is out, writes desktop build hashes to `ENGINE_SHA256`).

### Appearance
- **Dark theme and styles** → all theme colors moved into a palette (`theme_palette.dart`: light is the original, dark is derived from the same accent `#3972AA`); style and theme live in `appearance_preferences.dart`; the "Cozy" main screen → `lib/feature/server/servers/widget/cozy/`, "Y2K" and "Aero" → `lib/widgets/y2k/`, `lib/widgets/aero/`, the style carousel → `style_carousel.dart`; every style connects through the shared `server_connection_actions.dart`. The "What's new" dialog with the style pick → `whats_new_dialog.dart`. Settings are grouped.

### Marsik
- **Stuck-connection diagnostics** → after 10 s: is there a network - the system's word (Android: VALIDATED / CAPTIVE_PORTAL), and where there is none the step stays "not checked"; TCP to the server (timeout vs refused); TLS with the server's SNI and ALPN `h2`/`http/1.1` (a TrustTunnel server silently drops a foreign SNI or an unusable ALPN, so only a TLS alert counts as "answered"); if that dies, one verdict "the secure connection is cut" with no separate probe to a foreign host; the device clock is judged by the validity of the server's own certificate; other servers of the subscription get one TCP connection each, no TLS; then a real `CONNECT` with the credentials (403/404/405/407 = keys rejected, anything else = accepted) - only to a server with a verified certificate; then the subscription (404 = access ended; at most once per 5 minutes). Works mid-connect because the native service excludes the app itself from the tunnel → `lib/feature/vpn/domain/connection_diagnostics.dart`, `connection_watchdog.dart`.
- **Petting, compliments, purring** (the sound doesn't take audio focus from music) → `lib/feature/companion`.

### Security
- **Strict server certificate check** → without a certificate in the config, the native engine verifies the server through Android's store, which includes manually installed certificates (the Russian Ministry one too); with a certificate in the config it uses only that. So for servers without their own certificate the app supplies the system roots minus "Russian Trusted" → `endpoint_ca_resolver.dart`, `SecurityChannel.kt`; the same rule for the app's own checks → `server_tls.dart`.
- **Imports from elsewhere** → a `tt://` link or config file never switches on "Russian exit" by itself (Marsik asks); control characters and bidi marks are stripped from server and subscription names (`display_name.dart`); subscription, update manifest, list and APK downloads are size-capped (`limited_http.dart`). The Ministry CAs are dropped by name and by key fingerprint (SPKI SHA-256), on Android and on desktops (`desktop_ca_bundle.dart`); if a desktop's store can't be read, the engine gets Let's Encrypt's roots only, not the whole store.
- **Logs** → the subscription address is printed as host only; the sanitizer strips `/api/ct/…` and `AGE-SECRET-KEY-1…` → `trust_tunnel_sensitive_data_sanitizer.dart`.
- **Backups** → cloud backups and phone-to-phone transfers are disabled → `AndroidManifest.xml`, `res/xml/data_extraction_rules.xml`.
- **Connection log** → in a folder excluded from backups, wiped on app start and on any VPN disconnect → `plugins/vpn_plugin/.../NativeVpnImpl.kt`.
- **ML Kit telemetry** → the upload transport is removed from the manifest; the library then deletes the events → `AndroidManifest.xml`.
- **Screenshot protection for screens with keys** (FLAG_SECURE) → `lib/widgets/secure_screen.dart`.
- **Phone check, leak check** → `lib/feature/security` + `SecurityChannel.kt`; the exit address comes from `CONNECT 1.1.1.1:80` through the server and `/cdn-cgi/trace` (the app itself bypasses the tunnel, so it can't see the exit address directly).
- **Panic button** → the system's app data wipe (`clearApplicationUserData`). **Disguise** → two `activity-alias` entries (the default one keeps the 1.2.0 name, so home-screen shortcuts survive the update). **App lock** → `local_auth` above the whole navigator so it covers dialogs too.

### Other
- **Russian language and a language switch**, **first-run tutorial**, **server export/import by link and QR**.
- **Size** → WebP images, x86/x86_64 dropped from the APK, separate arm64 and universal builds.

## If something doesn't work

1. Wait 10 seconds - Marsik will run diagnostics and give a hint.
2. Refresh the subscription manually.
3. Try another server.
4. Logs: "Settings → Logs" → "Share" - send them to your VPN administrator.
