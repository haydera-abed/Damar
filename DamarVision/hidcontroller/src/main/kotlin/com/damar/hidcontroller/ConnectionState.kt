package com.damar.hidcontroller

/** Connection state of a [com.damar.hidcontroller.transport.MouseTransport]. */
public sealed interface ConnectionState {
    /** Not connected and not trying to connect. */
    public data object Idle : ConnectionState

    /** Setting up the link, or waiting for the peer (e.g. a Bluetooth host) to connect. */
    public data class Connecting(val detail: String) : ConnectionState

    /** Reports are being delivered to [peerName]. */
    public data class Connected(val peerName: String) : ConnectionState

    /** The link failed. Call connect again to retry. */
    public data class Error(val message: String, val cause: Throwable? = null) : ConnectionState
}
