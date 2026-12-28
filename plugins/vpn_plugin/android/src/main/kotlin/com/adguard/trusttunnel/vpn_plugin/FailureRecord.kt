package com.adguard.trusttunnel.vpn_plugin

/**
 * Why the engine could not reach the server: `{"cattunnel_failure":"NAME"}`
 * through `onConnectionInfo` (single server or hop 2) or `onHopInfo` (hop 1 or 2).
 * Names are `[a-z0-9_]+` (including `p2p_*` and `proxy_*`).
 */
internal object FailureRecord {
    private val RECORD = Regex("""\{"cattunnel_failure":"([a-z0-9_]+)"\}""")

    /** The failure name of a failure record, or null for any other record. */
    fun parse(info: String): String? = RECORD.matchEntire(info)?.groupValues?.get(1)

    /** A record of the failure kind, even if malformed: not a query log row. */
    fun isFailureRecord(info: String): Boolean = info.contains("\"cattunnel_failure\"")
}
