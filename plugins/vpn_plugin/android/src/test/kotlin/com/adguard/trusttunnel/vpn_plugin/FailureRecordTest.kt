package com.adguard.trusttunnel.vpn_plugin

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

internal class FailureRecordTest {
    @Test
    fun parsesAllEngineFailureCodes() {
        val codes = listOf(
            "connect",
            "hello_reset",
            "hello_no_answer",
            "proxy_config",
            "proxy_unreachable",
            "proxy_auth",
            "proxy_error",
            "proxy_server_unreachable",
            "proxy_server_refused",
            "proxy_server_timeout",
            "p2p_offline",
            "p2p_no_service",
            "p2p_no_path",
            "p2p_no_answer",
        )
        for (code in codes) {
            val json = """{"cattunnel_failure":"$code"}"""
            assertTrue(FailureRecord.isFailureRecord(json), code)
            assertEquals(code, FailureRecord.parse(json), code)
        }
    }

    @Test
    fun ignoresOtherRecords() {
        assertFalse(FailureRecord.isFailureRecord("""{"cattunnel_ping_ms":42}"""))
        assertNull(FailureRecord.parse("""{"cattunnel_ping_ms":42}"""))
        assertNull(FailureRecord.parse("""{"cattunnel_failure":"BAD-NAME"}"""))
    }
}
