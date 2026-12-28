package com.adguard.trusttunnel

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/**
 * Hands "opened from the Quick Settings tile" over to Dart, which then
 * connects to the last server even with auto-connect on launch disabled
 * (see CatTunnelQsTileService.openApp and AutoConnectOnLaunchSettingsScope).
 *
 * Cold start: Dart pulls the flag once via `consumeLaunchedFromTile`.
 * Already running (singleTask -> onNewIntent): pushed via `launchedFromTile`;
 * the tile also pushes it directly while the engine is alive (TileConnector).
 *
 * Also toggles FLAG_SECURE for screens that show keys (see SecureScreen on
 * the Dart side) and hosts [SecurityChannel].
 *
 * A FlutterFragmentActivity because local_auth (app lock) needs a
 * FragmentActivity for BiometricPrompt.
 *
 * Launched through the `.MainActivity` / `.LauncherCalculator` aliases (see
 * the manifest): the default alias keeps the pre-1.3.5 component name, so
 * home-screen shortcuts made by older versions keep working after updating.
 */
class CatTunnelActivity : FlutterFragmentActivity() {

    private var launchedFromTile = false
    private var tileLaunchChannel: MethodChannel? = null
    private var initialDeepLink: String? = null
    private var deepLinksChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Capture and strip any incoming link before super.onCreate so third-party
        // plugins (such as com.llfbandit.app_links) never log raw tt:// URIs with
        // embedded credentials to logcat.
        captureInitialDeepLink()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        deepLinksChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEEP_LINKS_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> result.success(initialDeepLink)
                    else -> result.notImplemented()
                }
            }
        }

        launchedFromTile = consumeTileExtra(intent)
        tileLaunchChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TILE_LAUNCH_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeLaunchedFromTile" -> {
                        result.success(launchedFromTile)
                        launchedFromTile = false
                    }
                    else -> result.notImplemented()
                }
            }
        }
        liveTileLaunchChannel = tileLaunchChannel

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_SCREEN_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    if (call.arguments == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cattunnel/issue_file").setMethodCallHandler { call, result ->
            if (call.method != "read") {
                result.notImplemented()
            } else {
                try {
                    val uri = android.net.Uri.parse(call.arguments as String)
                    require(uri.scheme == "content" || uri.scheme == "file")
                    val bytes = contentResolver.openInputStream(uri)?.use { stream ->
                        val out = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(4096)
                        while (out.size() <= 65536) {
                            val count = stream.read(buffer, 0, minOf(buffer.size, 65537 - out.size()))
                            if (count < 0) break
                            out.write(buffer, 0, count)
                        }
                        out.toByteArray() }
                    require(bytes != null && bytes.size <= 65536)
                    result.success(String(bytes, Charsets.UTF_8))
                } catch (_: Exception) {
                    result.error("issue_file", "Cannot read issue file", null)
                }
            }
        }

        SecurityChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        UpdateChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        AppsChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        TrafficChannel(flutterEngine.dartExecutor.binaryMessenger)
        KeystoreChannel(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        deepLinksChannel?.setMethodCallHandler(null)
        deepLinksChannel = null
        if (liveTileLaunchChannel === tileLaunchChannel) liveTileLaunchChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        val incomingLink = extractViewLink(intent)
        val safeIntent = if (intent.data != null || intent.clipData != null) stripDeepLink(intent) else intent
        setIntent(safeIntent)
        super.onNewIntent(safeIntent)

        if (incomingLink != null) {
            val channel = deepLinksChannel
            if (channel != null) {
                channel.invokeMethod("onLink", incomingLink)
            } else {
                initialDeepLink = incomingLink
            }
        }

        if (consumeTileExtra(safeIntent)) {
            tileLaunchChannel?.invokeMethod("launchedFromTile", null)
        }
    }

    private fun captureInitialDeepLink() {
        val current = intent ?: return
        val link = extractViewLink(current)
        if (link != null && initialDeepLink == null) {
            initialDeepLink = link
        }
        if (current.data != null || current.clipData != null) {
            setIntent(stripDeepLink(current))
        }
    }

    private fun extractViewLink(intent: Intent?): String? {
        if (intent == null) return null
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return null
        val action = intent.action
        if (action == Intent.ACTION_SEND ||
            action == Intent.ACTION_SEND_MULTIPLE ||
            action == Intent.ACTION_SENDTO
        ) {
            return null
        }
        val raw = intent.dataString
        return if (raw.isNullOrEmpty()) null else raw
    }

    private fun stripDeepLink(source: Intent): Intent = Intent(source).apply {
        data = null
        clipData = null
    }

    /**
     * Reads and clears the tile marker, ignoring re-deliveries from Recents.
     *
     * This activity is exported (launcher + tt:// links), so any app could
     * send the extra - it only counts when it carries [tileLaunchToken],
     * which never leaves this process (the tile service runs in it too).
     */
    private fun consumeTileExtra(intent: Intent?): Boolean {
        val token = intent?.getStringExtra(EXTRA_FROM_TILE) ?: return false

        intent.removeExtra(EXTRA_FROM_TILE)

        return token == tileLaunchToken &&
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0
    }

    companion object {
        const val EXTRA_FROM_TILE = "cattunnel.from_tile"
        private const val DEEP_LINKS_CHANNEL = "cattunnel/deep_links"
        private const val TILE_LAUNCH_CHANNEL = "cattunnel/tile_launch"
        private const val SECURE_SCREEN_CHANNEL = "cattunnel/secure_screen"

        /**
         * The running app's tile channel - set while its Flutter engine is
         * alive (also in the background), so the tile can ask Dart to
         * connect without opening a window (TileConnector).
         */
        @Volatile
        var liveTileLaunchChannel: MethodChannel? = null

        /** Per-process secret for [EXTRA_FROM_TILE]. */
        val tileLaunchToken: String = UUID.randomUUID().toString()
    }
}
