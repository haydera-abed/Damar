package com.damar.hidcontroller

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat

/** Runtime permission helpers. USB serial needs no runtime permission (the USB grant is per device). */
public object HidPermissions {

    /** Permissions to request (e.g. with `ActivityResultContracts.RequestMultiplePermissions`) before connecting. */
    public fun requiredRuntimePermissions(mode: TransportMode): Array<String> = when (mode) {
        TransportMode.BLUETOOTH_HID ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE)
            } else {
                emptyArray()
            }
        TransportMode.USB_SERIAL -> emptyArray()
    }

    /** True when every permission in [requiredRuntimePermissions] is granted. */
    public fun hasRuntimePermissions(context: Context, mode: TransportMode): Boolean =
        requiredRuntimePermissions(mode).all {
            ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
        }

    internal fun canConnectBluetooth(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
}
