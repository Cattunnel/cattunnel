package com.adguard.trusttunnel

import android.content.Context

object OwnVpn {
    /**
     * Whether *our* VPN service is up. The VPN service runs in this process, so
     * [VpnService.isAlive] answers directly without Binder IPC to ActivityManager.
     */
    @Suppress("UNUSED_PARAMETER")
    fun isActive(context: Context): Boolean = VpnService.isAlive()
}
