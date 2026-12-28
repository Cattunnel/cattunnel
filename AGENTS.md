# Agent Guide for CatTunnel Repository

Context and workflow rules for AI agents and contributors working on the CatTunnel Flutter client (`cattunnel`).

## Project Overview

CatTunnel is a cross-platform Flutter VPN client (Android, Windows, Linux, macOS, iOS) built as a fork of TrustTunnelFlutterClient. It talks to the native C++ network core (`cattunnel-engine`) via the local `plugins/vpn_plugin` Pigeon plugin and stores servers, routing profiles, and subscriptions in SQLite via Drift.

## Technical Context

- **Toolchain**: Flutter `3.38.3` / Dart `3.10.1` (pinned in `pubspec.yaml`; newer Dart SDKs fail pub resolution).
- **Storage**: Drift (`lib/data/database/app_database.dart`, currently schema v22) + `SharedPreferences`.
- **Platform bridge**: Pigeon (`plugins/vpn_plugin/pigeons/platform_api.dart`).
- **Localization**: ARB files in `lib/common/localization/arb/`, generated via `intl_utils`.
- **Vendored dependency**: `packages/dage` is a vendored upstream patch (see `pubspec.yaml` `dependency_overrides`); do not treat it as first-party code.

## Project Structure

```text
cattunnel/
├── lib/
│   ├── common/          # Shared utilities, theme, error types, localization, router
│   ├── data/            # Models, Drift database & migrations, datasources, repositories, sync
│   ├── di/              # DependencyFactory, RepositoryFactory, DependencyScope
│   ├── feature/         # Feature modules (vpn, server, routing, settings, subscriptions, traffic, ...)
│   └── widgets/         # Shared UI widgets and visual themes (citypop, aero, y2k)
├── plugins/vpn_plugin/  # Pigeon platform channel, INI/TOML config & tt:// deep-link codecs, native bridges
├── packages/            # Workspace packages (adg_share, tray_manager, window_manager) + vendored dage
├── test/                # Unit, widget, migration, and QA screenshot tests (`test/qa/`)
├── tools/
│   ├── check_dart_arch.py        # Dart import-cycle and layer-inversion linter
│   ├── engine_patch/             # Android AAR Kotlin patch builder (UPSTREAM-*.sha256 pins)
│   ├── engine_native/            # Native engine patches and build scripts
│   └── test_release_manifests.py # Release manifest generator tests
├── android/ ios/ linux/ macos/ windows/
├── docs/                # Bilingual user and protocol documentation
├── analysis_options.yaml
├── Makefile
└── pubspec.yaml
```

## Fresh Worktree Bootstrap

Generated files (`*.g.dart`, Pigeon bindings, `lib/common/localization/generated/`) are gitignored. In any freshly created git worktree, run before analyzing or testing:

```bash
flutter pub get
(cd plugins/vpn_plugin && flutter pub get)
make gen
make ln
```

For offline environments, pass `--offline` to `flutter pub get` and `PUB_FLAGS=--no-pub` to `make`.

## Build and Verification Commands

- `make gen` - run Drift `build_runner` and Pigeon codegen in `plugins/vpn_plugin`.
- `make ln` - regenerate localization files from ARB.
- `make check-quick` - fast pre-commit check: `flutter analyze` (`lib/` and `plugins/vpn_plugin`), `tools/check_dart_arch.py`, `plugins/vpn_plugin` tests, Python manifest tests, and unit/widget tests (excluding slow `test/qa/` screenshot suites).
- `make check` - full verification including `test/qa/`.
- `make check-arch` - run `python3 tools/check_dart_arch.py` to check Dart import cycles and layer inversions.
- `FLUTTER=/path/to/flutter DART=/path/to/dart make check-quick` - override SDK binaries when multiple Flutter versions are installed.

## Architecture and Code Guidelines

- **Unidirectional layers**:
  - `data/` must NEVER import `feature/`. Domain policies or models needed by `data/` belong in `data/model/` or `data/domain/` (or are passed in via interfaces).
  - `common/` should stay free of cycles with `di/`, `widgets/`, and `feature/`. Do not import the barrel `common/extensions/context_extensions.dart` from `common/router/` or `widgets/` when `Theme.of(context)` suffices.
  - Keep `lib/` free of file-level import cycles (verified by `python3 tools/check_dart_arch.py`).
- **Single source of truth for VPN configuration**:
  - Build `Endpoint` and `Configuration` in one helper inside `VpnDataSourceImpl` so `start()` and `updateConfiguration()` cannot drift apart.
- **Thin widgets, testable domain controllers**:
  - Keep orchestration logic (anti-DPI rounds, connection state machine, log buffering) in pure Dart classes so it can be unit-tested without `WidgetTester`.
- **Tests**:
  - Always run both root tests AND `plugins/vpn_plugin` tests when touching `ServerData`, `Endpoint`, codecs, deep links, or VPN configuration.
  - Tests must use `Directory.systemTemp` (never assume repo-relative temp folders like `evidence/` exist).
- **Hygiene**:
  - Never commit secrets, real server IPs, domains, credentials, or private keys.
  - Keep comments brief and purposeful; do not use emoji.
  - Keep commit subjects concise and imperative.
