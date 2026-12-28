// plugins/vpn_plugin/android/src/main/kotlin/com/adguard/trusttunnel/vpn_plugin/NativeVpnImpl.kt
package com.adguard.trusttunnel.vpn_plugin

import android.content.Context
import android.os.Handler
import android.os.Looper
import java.util.ArrayDeque
import java.util.Queue
import com.adguard.trusttunnel.AppNotifier
import com.adguard.trusttunnel.Logger
import com.adguard.trusttunnel.VpnService
import io.flutter.plugin.common.EventChannel
import java.io.File

class NativeVpnImpl(
    private val appContext: Context
) : EventChannel.StreamHandler, AppNotifier {

    private var events: EventChannel.EventSink? = null
    private var currentState = VpnManagerState.DISCONNECTED
    private val main = Handler(Looper.getMainLooper())
    private val log = Logger("VPN_PLUGIN")

    val queryLogHandler: QueryLogStreamHandler = QueryLogStreamHandler()

    /** Why the server couldn't be reached, see [onConnectionInfo]. */
    val failureHandler: FailureStreamHandler = FailureStreamHandler()

    /** What the engine saw in the last session to the endpoint, see [onConnectionInfo]. */
    val diagnosticHandler: DiagnosticStreamHandler = DiagnosticStreamHandler()

    /** The ping of the endpoint the engine picked, see [PingRecord]. */
    val pingHandler: PingStreamHandler = PingStreamHandler()

    /** Where the server was reached with the right certificate (own engine build). */
    val addressHandler: AddressStreamHandler = AddressStreamHandler()

    /** Where the home server (P2P) answered after certificate verification. Never logged. */
    val p2pAddressHandler: P2pAddressStreamHandler = P2pAddressStreamHandler()

    /** Per-hop states and failures for a two-hop chain. */
    val hopHandler: HopEventStreamHandler = HopEventStreamHandler()

    /**
     * The query log is a per-connection record (domain, destination, time) -
     * effectively browsing history. Keep it session-scoped: outside backups
     * (noBackupFilesDir), wiped on every app start and every disconnect (see
     * [onStateChanged]). The
     * vendor ring buffer reopens the file by path on each append, so deleting
     * it in between is safe.
     */
    private val queryLogFile = File(appContext.noBackupFilesDir, QUERY_LOG_FILE_NAME)

    init {
        VpnService.initialize(appContext)
        // 1.2.0 and older kept it in filesDir, where it was backed up.
        File(appContext.filesDir, QUERY_LOG_FILE_NAME).delete()
        queryLogFile.delete()
        VpnService.setAppNotifier(queryLogFile, this)
    }

    fun startPrepared(ctx: Context, config: String) {
        log.info("startPrepared()")
        // false: no endless recovery after a failed first connect - retrying one
        // address forever looks like a flood to the TSPU; the app keeps its own backoff.
        VpnService.start(ctx, config, false)
    }

    fun startChainPrepared(ctx: Context, firstHopConfig: String, config: String) {
        log.info("startChainPrepared()")
        VpnService.startChain(ctx, firstHopConfig, config, false)
    }

    fun stop() {
        log.info("stop()")
        VpnService.stop(appContext)
    }

    fun exportLogs(): List<String> {
        log.info("exportLogs()")
        return VpnService.exportLogs(appContext)
    }

    fun clearLogs() {
        log.info("clearLogs()")
        VpnService.clearLogs()
    }

    fun getAppProxyInfo(): AppProxyInfo? = AppProxyRecord.parse(VpnService.getAppProxyInfo())

    fun getCurrentState(): VpnManagerState = currentState

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        log.info("onListen() -> subscribe state notifier")
        this.events = events
        postEvent(currentState.ordinal)
    }

    override fun onCancel(arguments: Any?) {
        log.info("onCancel() -> unsubscribe")
        try {
            events = null
        } catch (t: Throwable) {
            log.warn("clearStateNotifier failed", t)
        }
    }

    override fun onStateChanged(state: Int) {
        log.info("onStateChanged($state)")
        currentState = VpnManagerState.entries[state]
        // Any way the tunnel went down (app, QS tile, system settings).
        if (currentState == VpnManagerState.DISCONNECTED) {
            queryLogFile.delete()
            queryLogHandler.clear()
        }
        postEvent(state)
    }

    override fun onConnectionInfo(info: String) {
        log.debug("onConnectionInfo")
        // Our engine build sends {"cattunnel_failure":"..."} here after every
        // failed attempt: why the server couldn't be reached. Not a query log record.
        if (FailureRecord.isFailureRecord(info)) {
            FailureRecord.parse(info)?.let(failureHandler::onFailure)
            return
        }
        DIAGNOSTIC_RECORD.matchEntire(info)?.let {
            diagnosticHandler.onDiagnostic(it.groupValues[1])
            return
        }
        if (PingRecord.isPingRecord(info)) {
            PingRecord.parse(info)?.let(pingHandler::onPing)
            return
        }
        if (AddressRecord.isAddressRecord(info)) {
            AddressRecord.parse(info)?.let(addressHandler::onAddress)
            return
        }
        if (info.startsWith("{\"cattunnel_")) {
            return
        }
        queryLogHandler.onQueryLog(info)
    }

    override fun onP2pAddress(address: String) {
        // Home address: never log it.
        p2pAddressHandler.onP2pAddress(address)
    }

    override fun onHopStateChanged(hop: Int, state: Int) {
        log.info("onHopStateChanged($hop, $state)")
        hopHandler.onHopState(hop, state)
    }

    override fun onHopInfo(hop: Int, info: String) {
        if (FailureRecord.isFailureRecord(info)) {
            FailureRecord.parse(info)?.let { hopHandler.onHopFailure(hop, it) }
        }
    }

    private fun postEvent(value: Any) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            events?.success(value)
        } else {
            main.post { events?.success(value) }
        }
    }
}

private const val QUERY_LOG_FILE_NAME = "query_log.dat"

/** The engine's verdict about the last session: {"cattunnel_diagnostic":"symptom=... up=..."}. */
private val DIAGNOSTIC_RECORD = Regex("""\{"cattunnel_diagnostic":"([a-z0-9_= ]+)"\}""")

/** Live only: a failure nobody listened to is stale by the next listen. */
class FailureStreamHandler : EventChannel.StreamHandler {
    private var events: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun onFailure(failure: String) {
        main.post { events?.success(failure) }
    }
}

/** Live only: a verdict nobody listened to is stale by the next listen. */
class DiagnosticStreamHandler : EventChannel.StreamHandler {
    private var events: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun onDiagnostic(diagnostic: String) {
        main.post { events?.success(diagnostic) }
    }
}

/** Live only: the ping belongs to the connection being made now. */
class PingStreamHandler : EventChannel.StreamHandler {
    private var events: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun onPing(milliseconds: Int) {
        main.post { events?.success(milliseconds) }
    }
}

/** Live only: Dart ties the address to the server it is connecting to. */
class AddressStreamHandler : EventChannel.StreamHandler {
    private var events: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun onAddress(address: String) {
        main.post { events?.success(address) }
    }
}

/** Live only: home P2P address (`IP:port`). Never logged or buffered. */
class P2pAddressStreamHandler : EventChannel.StreamHandler {
    private var events: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun onP2pAddress(address: String) {
        main.post { events?.success(address) }
    }
}

/** Live only: per-hop state and failure events for a two-hop chain. */
class HopEventStreamHandler : EventChannel.StreamHandler {
    private var events: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun onHopState(hop: Int, state: Int) {
        main.post { events?.success(mapOf("hop" to hop, "state" to state)) }
    }

    fun onHopFailure(hop: Int, failure: String) {
        main.post { events?.success(mapOf("hop" to hop, "failure" to failure)) }
    }
}

class QueryLogStreamHandler : EventChannel.StreamHandler {

    companion object {
        private const val MAX_QUEUED_LOGS = 500
    }

    private val lock = Any()
    private var events: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())
    private val queue: Queue<String> = ArrayDeque(MAX_QUEUED_LOGS)
    private val log = Logger("VPN_PLUGIN")

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        log.info("QueryLog#onListen() -> subscribe state notifier")
        val buffered: List<String>
        synchronized(lock) {
            this.events = events
            buffered = ArrayList(queue)
            queue.clear()
        }
        if (events != null && buffered.isNotEmpty()) {
            for (entry in buffered) {
                postEvent(events, entry)
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        log.info("QueryLog#onCancel() -> unsubscribe")
        synchronized(lock) {
            events = null
        }
    }

    fun clear() {
        synchronized(lock) {
            queue.clear()
        }
    }

    private fun postEvent(sink: EventChannel.EventSink, value: Any) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            sink.success(value)
        } else {
            main.post {
                val active = synchronized(lock) { events }
                if (active === sink) {
                    active.success(value)
                }
            }
        }
    }

    fun onQueryLog(log: String) {
        val sink = synchronized(lock) {
            val current = events
            if (current == null) {
                while (queue.size >= MAX_QUEUED_LOGS) {
                    queue.poll()
                }
                queue.offer(log)
                null
            } else {
                current
            }
        }
        if (sink != null) {
            postEvent(sink, log)
        }
    }
}
