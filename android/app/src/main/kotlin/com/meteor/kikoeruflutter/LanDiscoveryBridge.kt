package com.meteor.kikoeruflutter

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.InetAddress
import java.net.NetworkInterface
import java.util.concurrent.Executors
import javax.jmdns.JmDNS
import javax.jmdns.NetworkTopologyDiscovery
import javax.jmdns.ServiceEvent
import javax.jmdns.ServiceInfo
import javax.jmdns.ServiceListener
import javax.jmdns.impl.NetworkTopologyDiscoveryImpl

/**
 * LAN discovery bridge using JmDNS.
 *
 * The approach mirrors Moonlight's JmDNSDiscoveryAgent: acquire a Wi-Fi
 * multicast lock, ignore the (sometimes wrong) multicast capability reported
 * by the network interface, and let JmDNS resolve both the service and its
 * A record. This avoids Android's system resolver, which cannot resolve
 * `.local` names inside a browser/app.
 */
class LanDiscoveryBridge(
    context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.meteor.kikoeruflutter/lan_discovery"
        private const val SERVICE_TYPE = "_kikoeru._tcp.local."
    }

    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val wifiManager =
        appContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    private val seen = HashSet<String>()

    private var multicastLock: WifiManager.MulticastLock? = null
    private var jmdns: JmDNS? = null

    @Volatile
    private var running = false

    init {
        channel.setMethodCallHandler(this)
        NetworkTopologyDiscovery.Factory.setClassDelegate {
            MyNetworkTopologyDiscovery()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                start()
                result.success(null)
            }
            "stop" -> {
                stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun start() {
        stop()
        running = true

        executor.execute {
            try {
                val lock = wifiManager.createMulticastLock("KikoFlu mDNS")
                lock.setReferenceCounted(false)
                lock.acquire()

                val service = JmDNS.create()
                if (!running) {
                    service.close()
                    if (lock.isHeld) lock.release()
                    return@execute
                }

                synchronized(this) {
                    multicastLock = lock
                    jmdns = service
                }

                service.addServiceListener(SERVICE_TYPE, serviceListener)
                mainHandler.post { channel.invokeMethod("onStarted", null) }
            } catch (e: Exception) {
                stop()
                mainHandler.post {
                    channel.invokeMethod("onError", e.message ?: e.toString())
                }
            }
        }
    }

    private fun stop() {
        running = false

        var service: JmDNS? = null
        var lock: WifiManager.MulticastLock? = null
        synchronized(this) {
            service = jmdns
            jmdns = null
            lock = multicastLock
            multicastLock = null
            seen.clear()
        }

        try {
            service?.removeServiceListener(SERVICE_TYPE, serviceListener)
        } catch (_: Exception) {
        }
        try {
            service?.close()
        } catch (_: Exception) {
        }
        try {
            if (lock?.isHeld == true) lock.release()
        } catch (_: Exception) {
        }
    }

    fun dispose() {
        stop()
        channel.setMethodCallHandler(null)
        executor.shutdownNow()
    }

    private val serviceListener = object : ServiceListener {
        override fun serviceAdded(event: ServiceEvent) {
            try {
                val info = jmdns?.getServiceInfo(event.type, event.name, 1000)
                if (info != null) {
                    report(info)
                } else {
                    jmdns?.requestServiceInfo(event.type, event.name)
                }
            } catch (_: Exception) {
            }
        }

        override fun serviceRemoved(event: ServiceEvent) {
            // Nothing to do: the scan window is short.
        }

        override fun serviceResolved(event: ServiceEvent) {
            val info = event.info ?: return
            report(info)
        }
    }

    private fun report(info: ServiceInfo) {
        val port = info.port
        if (port <= 0) return

        for (address in info.inet4Addresses) {
            // Avahi also publishes 127.0.0.1 on loopback. Never offer that to
            // the phone: it would point back at the phone itself.
            if (address.isLoopbackAddress || address.isLinkLocalAddress) continue
            val ip = address.hostAddress ?: continue
            val key = "${info.name}|$ip|$port"
            val isNew = synchronized(seen) { seen.add(key) }
            if (!isNew) continue

            val payload = mapOf(
                "name" to (info.name ?: ip),
                "host" to ip,
                "port" to port,
            )
            mainHandler.post {
                channel.invokeMethod("onService", payload)
            }
        }
    }

    class MyNetworkTopologyDiscovery : NetworkTopologyDiscoveryImpl() {
        override fun useInetAddress(
            networkInterface: NetworkInterface,
            interfaceAddress: InetAddress,
        ): Boolean {
            return try {
                if (!networkInterface.isUp) return false
                // Some devices report that multicast is unsupported even though
                // it works. Only skip loopback interfaces here.
                !networkInterface.isLoopback
            } catch (_: Exception) {
                false
            }
        }
    }
}
