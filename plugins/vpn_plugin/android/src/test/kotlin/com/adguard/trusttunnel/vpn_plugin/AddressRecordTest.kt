package com.adguard.trusttunnel.vpn_plugin

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The engine's verified address of the server, see [AddressRecord]. */
internal class AddressRecordTest {
    @Test
    fun readsTheAddress() {
        assertEquals("192.0.2.1:443", AddressRecord.parse("""{"cattunnel_endpoint_address":"192.0.2.1:443"}"""))
        assertEquals("[2001:db8::1]:443", AddressRecord.parse("""{"cattunnel_endpoint_address":"[2001:db8::1]:443"}"""))
    }

    @Test
    fun anythingElseIsNoAddress() {
        assertNull(AddressRecord.parse("""{"cattunnel_endpoint_address":"vpn.example.org:443"}"""))
        assertNull(AddressRecord.parse("""{"cattunnel_ping_ms":87}"""))
        assertTrue(AddressRecord.isAddressRecord("""{"cattunnel_endpoint_address":""}"""))
        assertFalse(AddressRecord.isAddressRecord("""{"domain":"example.org"}"""))
    }
}
