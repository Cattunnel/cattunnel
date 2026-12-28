FLUTTER ?= flutter
DART ?= dart
PYTHON ?= python3
PUB_FLAGS ?=

.PHONY: gen ln init release-android aux-setup-android-signing \
        check check-quick check-arch \
        ci-lint-dart ci-test-flutter ci-test-plugin ci-test-tools \
        ci-build-android-apk ci-build-android-aab \
        ci-setup-ruby ci-setup-gpr \
        ci-fastlane-build-ipa ci-fastlane-build-simulator \
        ci-fastlane-build-ios ci-fastlane-build-ios-simulator \
        ci-setup-ruby-macos

gen:
	@echo "* Starting code generation... *"
	@$(DART) run build_runner build --delete-conflicting-outputs
	@$(MAKE) -C plugins/vpn_plugin gen
	@echo "* Code generation successful *"

ln:
	@echo "* Generating localizations *"
	@$(DART) run intl_utils:generate

init:
	@echo "* Running flutter clean *"
	@$(FLUTTER) clean
	@echo "* Getting latest dependencies *"
	@$(FLUTTER) pub get
	@echo "* Running build runner *"
	@$(DART) run build_runner build --delete-conflicting-outputs
	@$(DART) run intl_utils:generate
	@$(MAKE) -C plugins/vpn_plugin init

.dart_tool/package_config.json: pubspec.yaml pubspec.lock
	@echo "* Resolving dependencies... *"
	@flutter pub get 2>&1 | \
		grep -v 'untranslated message' | \
		grep -v 'To see a detailed report' | \
		grep -v 'untranslated-messages-file' | \
		grep -v 'This will generate' | cat
	@echo "* Dependencies resolved. *"

lib/common/localization/generated/l10n.dart: .dart_tool/package_config.json lib/common/localization/arb/*.arb
	@echo "* Generating localization... *"
	@dart run intl_utils:generate 2>&1 | \
		grep -v 'untranslated message' | \
		grep -v 'untranslated-messages-file' | \
		grep -v 'This will generate' | cat
	@flutter gen-l10n 2>&1 | \
		grep -v 'untranslated message' | \
		grep -v 'untranslated-messages-file' | \
		grep -v 'This will generate' | cat
	@echo "* Localization generated. *"

.dart_tool/build/entrypoint/build.dart: lib/common/localization/generated/l10n.dart
	@echo "* Starting code generation... *"
	@dart run build_runner build --delete-conflicting-outputs
	@$(MAKE) -C plugins/vpn_plugin gen
	@echo "* Code generation successful *"

aux-setup-android-signing:
	@echo "Enter password for Android keystore (will be used for keystore AND written to android/local.properties):"
	@read -s PASSWORD; echo ""; \
	echo "* Generating android/trusttunnel.keystore (alias: trusttunnel) *"; \
	mkdir -p android; \
	rm -f android/trusttunnel.keystore; \
	keytool -genkeypair -v \
		-keystore android/trusttunnel.keystore \
		-alias trusttunnel \
		-keyalg RSA \
		-keysize 2048 \
		-validity 10500 \
		-sigalg SHA256withRSA \
		-storepass $$PASSWORD \
		-keypass $$PASSWORD; \
	echo "* Updating android/local.properties (preserve other keys; replace signingConfigKey* only) *"; \
	touch android/local.properties; \
	grep -vE '^[[:space:]]*signingConfigKey(Alias|Password|StorePath|StorePassword)[[:space:]]*=' android/local.properties > android/local.properties.tmp || true; \
	mv android/local.properties.tmp android/local.properties; \
	printf "%s\n" \
		"signingConfigKeyAlias=trusttunnel" \
		"signingConfigKeyPassword=$$PASSWORD" \
		"signingConfigKeyStorePath=./trusttunnel.keystore" \
		"signingConfigKeyStorePassword=$$PASSWORD" \
		>> android/local.properties; \
	echo "* Android signing setup done. *"

release-android:
	@echo "* Building Android release (AAB) *"
	@flutter build appbundle --release
	@echo "* Android release build done *"

ci-lint-dart:
	@echo "* Running flutter analyze (lib + plugins/vpn_plugin) *"
	@$(FLUTTER) analyze $(PUB_FLAGS) lib
	@(cd plugins/vpn_plugin && $(FLUTTER) analyze $(PUB_FLAGS))
	@echo "* Lint OK *"

check-arch:
	@echo "* Checking Dart architecture (cycles & layer boundaries) *"
	@$(PYTHON) tools/check_dart_arch.py --strict
	@echo "* Architecture OK *"

ci-test-plugin:
	@echo "* Running plugins/vpn_plugin tests *"
	@(cd plugins/vpn_plugin && $(FLUTTER) test $(PUB_FLAGS))
	@echo "* Plugin tests OK *"

ci-test-tools:
	@echo "* Running release manifest tests *"
	@$(PYTHON) -m unittest tools/test_release_manifests.py
	@echo "* Tool tests OK *"

ci-test-flutter: ci-test-plugin
	@echo "* Running flutter test *"
	@$(FLUTTER) test $(PUB_FLAGS)
	@echo "* Tests OK *"

check-quick: ci-lint-dart check-arch ci-test-plugin ci-test-tools
	@echo "* Running fast flutter tests (excluding test/qa) *"
	@$(FLUTTER) test $(PUB_FLAGS) $$(find test -maxdepth 1 -name '*_test.dart') test/common test/data test/feature test/widgets
	@echo "* Quick check OK *"

check: ci-lint-dart check-arch ci-test-tools ci-test-flutter
	@echo "* Full check OK *"

ci-setup-gpr:
	@if [ -z "$$GPR_KEY" ]; then \
		echo "ERROR: GPR_KEY env var is not set"; exit 1; \
	fi
	@echo "* GPR_KEY is set *"

ci-setup-ruby:
	@echo "* Setting up Ruby gems (ios/) *"
	@cd ios && bundle config set --local path '.bundle/vendor' && bundle install
	@echo "* Ruby setup done *"

ci-setup-ruby-macos:
	@echo "* Setting up Ruby gems (macos/) *"
	@cd macos && bundle config set --local path '.bundle/vendor' && bundle install
	@echo "* Ruby setup done *"

ci-build-android-apk: .dart_tool/build/entrypoint/build.dart
	@if [ -z "$$PROJECT_VERSION" ]; then \
		echo "ERROR: PROJECT_VERSION env var is not set"; exit 1; \
	fi
	@if [ -z "$$BUILD_NUMBER" ]; then \
		echo "ERROR: BUILD_NUMBER env var is not set"; exit 1; \
	fi
	@echo "* Building Android APK (release) *"
	@flutter build apk --release \
		--build-name=$$PROJECT_VERSION \
		--build-number=$$BUILD_NUMBER
	@echo "* Android APK build done *"

ci-build-android-aab: .dart_tool/build/entrypoint/build.dart
	@if [ -z "$$PROJECT_VERSION" ]; then \
		echo "ERROR: PROJECT_VERSION env var is not set"; exit 1; \
	fi
	@if [ -z "$$BUILD_NUMBER" ]; then \
		echo "ERROR: BUILD_NUMBER env var is not set"; exit 1; \
	fi
	@echo "* Building Android AAB (release) *"
	@flutter build appbundle --release \
		--build-name=$$PROJECT_VERSION \
		--build-number=$$BUILD_NUMBER
	@echo "* Android AAB build done *"

ci-fastlane-build-ipa: ci-setup-gpr ci-setup-ruby
	@echo "* Building iOS IPA via fastlane *"
	@cd ios && bundle exec fastlane build_ipa type:"$${BUILD_TYPE:-adhoc}"
	@echo "* iOS IPA build done *"

ci-fastlane-build-simulator: ci-setup-gpr ci-setup-ruby
	@echo "* Building iOS Simulator app via fastlane *"
	@cd ios && bundle exec fastlane build_simulator_app_and_zip
	@echo "* iOS Simulator build done *"

ci-fastlane-build-ios: ci-fastlane-build-ipa

ci-fastlane-build-ios-simulator: ci-fastlane-build-simulator

ci-fastlane-build-macos: ci-setup-gpr ci-setup-ruby-macos
	@echo "* Building macOS app via fastlane *"
	@cd macos && bundle exec fastlane build_and_package type:"$${BUILD_TYPE:-developer_id}"
	@echo "* macOS build done *"