package com.damar.hidcontroller.transport.usb

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Build
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume

/** Suspends until the user answers the system USB permission dialog. */
internal object UsbPermission {

    suspend fun request(context: Context, usbManager: UsbManager, device: UsbDevice): Boolean {
        if (usbManager.hasPermission(device)) return true
        val action = "${context.packageName}.hidcontroller.USB_PERMISSION"

        return suspendCancellableCoroutine { cont ->
            val unregistered = AtomicBoolean(false)
            lateinit var receiver: BroadcastReceiver
            fun unregister() {
                if (unregistered.compareAndSet(false, true)) {
                    try {
                        context.unregisterReceiver(receiver)
                    } catch (e: IllegalArgumentException) {
                        // Already unregistered.
                    }
                }
            }
            receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context, intent: Intent) {
                    if (intent.action != action) return
                    val answered = IntentCompat.getParcelableExtra(intent, UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                    if (answered != null && answered.deviceName != device.deviceName) return
                    unregister()
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    if (cont.isActive) cont.resume(granted)
                }
            }
            // The broadcast is sent through our own PendingIntent, so a non-exported receiver gets it.
            ContextCompat.registerReceiver(context, receiver, IntentFilter(action), ContextCompat.RECEIVER_NOT_EXPORTED)
            cont.invokeOnCancellation { unregister() }

            // The system adds EXTRA_DEVICE / EXTRA_PERMISSION_GRANTED, so the PendingIntent must be
            // mutable; Android 14+ only allows that for an explicit (package-scoped) intent.
            val intent = Intent(action).setPackage(context.packageName)
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            val pendingIntent = PendingIntent.getBroadcast(context, device.deviceId, intent, flags)
            usbManager.requestPermission(device, pendingIntent)
        }
    }
}
