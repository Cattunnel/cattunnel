package com.adguard.trusttunnel.vpn_plugin

/**
 * Where the engine reached the server given by name and found the right
 * certificate: {"cattunnel_endpoint_address":"IP:port"} through onConnectionInfo.
 * Dart keeps it for the day DNS is silent or lies (EndpointAddress).
 */
internal object AddressRecord {
    private val RECORD = Regex("""\{\s*"cattunnel_endpoint_address"\s*:\s*"([0-9A-Fa-f:.\[\]]{3,64})"\s*\}""")

    /** "IP:port" of an address record, or null for any other record. */
    fun parse(info: String): String? = RECORD.matchEntire(info)?.groupValues?.get(1)

    /** A record of the address kind, even a malformed one: not a query log row. */
    fun isAddressRecord(info: String): Boolean = info.contains("\"cattunnel_endpoint_address\"")
}
