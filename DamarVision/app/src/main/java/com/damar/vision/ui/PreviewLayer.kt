package com.damar.vision.ui

import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.camera.view.PreviewView
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import com.damar.vision.source.FrameSourceManager
import com.damar.vision.source.PreviewTarget
import com.damar.vision.source.SourceType

/**
 * The live picture of the active input. Only the active input's view exists, so there is never more
 * than one surface competing for the screen. The caller sizes [modifier] to the stream's aspect ratio,
 * which is what keeps the capture card picture from being stretched.
 */
@Composable
fun PreviewLayer(active: SourceType?, sources: FrameSourceManager, modifier: Modifier = Modifier) {
    when (active) {
        SourceType.UVC -> key(SourceType.UVC) {
            AndroidView(
                modifier = modifier,
                factory = { context ->
                    SurfaceView(context).apply {
                        holder.addCallback(object : SurfaceHolder.Callback {
                            override fun surfaceCreated(holder: SurfaceHolder) = Unit
                            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
                                sources.setUvcPreview(PreviewTarget.PlainSurface(holder.surface, width, height))
                            }
                            override fun surfaceDestroyed(holder: SurfaceHolder) {
                                sources.setUvcPreview(null)
                            }
                        })
                    }
                },
                onRelease = { sources.setUvcPreview(null) },
            )
        }
        SourceType.PC_STREAM -> key(SourceType.PC_STREAM) {
            AndroidView(
                modifier = modifier,
                factory = { context ->
                    SurfaceView(context).apply {
                        holder.addCallback(object : SurfaceHolder.Callback {
                            override fun surfaceCreated(holder: SurfaceHolder) = Unit
                            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
                                sources.setPcStreamPreview(PreviewTarget.PlainSurface(holder.surface, width, height))
                            }
                            override fun surfaceDestroyed(holder: SurfaceHolder) {
                                sources.setPcStreamPreview(null)
                            }
                        })
                    }
                },
                onRelease = { sources.setPcStreamPreview(null) },
            )
        }
        SourceType.CAMERA, null -> key(SourceType.CAMERA) {
            AndroidView(
                modifier = modifier,
                factory = { context ->
                    PreviewView(context).apply {
                        scaleType = PreviewView.ScaleType.FIT_CENTER
                        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
                        sources.setCameraPreview(PreviewTarget.CameraXSurfaceProvider(surfaceProvider))
                    }
                },
                onRelease = { sources.setCameraPreview(null) },
            )
        }
    }
}
