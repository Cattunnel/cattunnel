package com.adguard.trusttunnel.vpn_plugin

/**
 * Parser for the engine's loopback SOCKS5 app-proxy record:
 * `APP_PROXY host=127.0.0.1 port=43210 user=cattunnel-app pass=<hex>`.
 */
internal object AppProxyRecord {
    private const val PREFIX = "APP_PROXY "

    fun parse(raw: String?): AppProxyInfo? {
        if (raw == null || !raw.startsWith(PREFIX)) return null
        val rest = raw.substring(PREFIX.length).trim()
        if (rest.isEmpty() || rest == "off") return null

        var host = ""
        var port = 0L
        var user = ""
        var pass = ""

        for (token in rest.split(' ')) {
            val eq = token.indexOf('=')
            if (eq <= 0) continue
            val key = token.substring(0, eq)
            val value = token.substring(eq + 1)
            when (key) {
                "host" -> host = value
                "port" -> {
                    val p = value.toLongOrNull() ?: return null
                    if (p < 1L || p > 65535L) return null
                    port = p
                }
                "user" -> user = value
                "pass" -> pass = value
            }
        }
        if (host.isEmpty() || port <= 0L || user.isEmpty() || pass.isEmpty()) return null
        return AppProxyInfo(host = host, port = port, username = user, password = pass)
    }
}
