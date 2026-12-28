package com.adguard.trusttunnel.vpn_plugin

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

internal class AppProxyRecordTest {
    @Test
    fun parsesValidAppProxyLine() {
        val parsed = AppProxyRecord.parse("APP_PROXY host=127.0.0.1 port=43210 user=cattunnel-app pass=deadbeef1234")
        assertEquals(AppProxyInfo("127.0.0.1", 43210L, "cattunnel-app", "deadbeef1234"), parsed)
    }

    @Test
    fun rejectsOffEmptyOrMalformedLines() {
        assertNull(AppProxyRecord.parse(null))
        assertNull(AppProxyRecord.parse(""))
        assertNull(AppProxyRecord.parse("APP_PROXY off"))
        assertNull(AppProxyRecord.parse("APP_PROXY host=127.0.0.1 port=0 user=u pass=p"))
        assertNull(AppProxyRecord.parse("APP_PROXY host=127.0.0.1 port=70000 user=u pass=p"))
        assertNull(AppProxyRecord.parse("APP_PROXY host=127.0.0.1 port=1080 user=u"))
    }
}
