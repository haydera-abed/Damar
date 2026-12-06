package com.damar.vision.net

import java.net.Inet4Address
import java.net.NetworkInterface

/** Finds the IPv4 addresses other devices on the local network can reach this phone at. */
object LocalAddresses {

    /**
     * Site-local IPv4 addresses of interfaces that are up, Wi-Fi and hotspot interfaces first
     * (`wlan*`, `ap*`, `swlan*`), then Ethernet, then anything else. Mobile-data interfaces
     * (`rmnet*`, `ccmni*`) are left out because they are not reachable from the LAN.
     */
    fun lanIpv4(): List<String> {
        val interfaces = try {
            NetworkInterface.getNetworkInterfaces()?.toList().orEmpty()
        } catch (e: Exception) {
            emptyList()
        }
        return interfaces
            .filter { runCatching { it.isUp && !it.isLoopback && !it.isVirtual }.getOrDefault(false) }
            .filterNot { CELLULAR.any { prefix -> it.name.startsWith(prefix) } }
            .flatMap { nif ->
                nif.inetAddresses.toList()
                    .filterIsInstance<Inet4Address>()
                    .filter { it.isSiteLocalAddress }
                    .map { rank(nif.name) to it.hostAddress.orEmpty() }
            }
            .filter { it.second.isNotEmpty() }
            .sortedBy { it.first }
            .map { it.second }
            .distinct()
    }

    private fun rank(name: String) = when {
        name.startsWith("wlan") || name.startsWith("ap") || name.startsWith("swlan") -> 0
        name.startsWith("eth") -> 1
        else -> 2
    }

    private val CELLULAR = listOf("rmnet", "ccmni", "pdp", "v4-rmnet")
}
