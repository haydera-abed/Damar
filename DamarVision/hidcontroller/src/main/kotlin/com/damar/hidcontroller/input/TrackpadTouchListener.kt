package com.damar.hidcontroller.input

import android.annotation.SuppressLint
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import com.damar.hidcontroller.HidMouseController
import com.damar.hidcontroller.MouseButton
import kotlin.math.abs

/**
 * Turns any View into a laptop-style trackpad for a [HidMouseController]:
 *
 * - one finger drag: move the pointer
 * - one finger tap: left click
 * - two finger tap: right click; three finger tap: middle click
 * - two finger drag: scroll (Bluetooth only)
 *
 * Usage: `view.setOnTouchListener(TrackpadTouchListener(view, controller))`
 */
public class TrackpadTouchListener(
    view: View,
    private val controller: HidMouseController,
) : View.OnTouchListener {

    /** Pixels of two-finger travel per wheel notch. */
    public var pixelsPerScrollStep: Float = 40f

    /** Fingers moving down scroll the content down, as on a phone. */
    public var naturalScrolling: Boolean = true

    private val touchSlop = ViewConfiguration.get(view.context).scaledTouchSlop.toFloat()
    private val tapTimeoutMs = ViewConfiguration.getTapTimeout().toLong() + TAP_EXTRA_MS

    private var lastX = 0f
    private var lastY = 0f
    private var travel = 0f
    private var maxPointers = 0
    private var downTimeMs = 0L
    private var scrollAccumulator = 0f

    @SuppressLint("ClickableViewAccessibility") // Clicks are forwarded to performClick below.
    override fun onTouch(v: View, event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downTimeMs = event.eventTime
                travel = 0f
                maxPointers = 1
                scrollAccumulator = 0f
                rebase(event)
            }
            MotionEvent.ACTION_POINTER_DOWN -> {
                maxPointers = maxOf(maxPointers, event.pointerCount)
                rebase(event)
            }
            MotionEvent.ACTION_POINTER_UP -> rebase(event, excludeIndex = event.actionIndex)
            MotionEvent.ACTION_MOVE -> {
                val (x, y) = centroid(event)
                val dx = x - lastX
                val dy = y - lastY
                lastX = x
                lastY = y
                travel += abs(dx) + abs(dy)
                if (travel < touchSlop) return true

                if (event.pointerCount == 1) {
                    controller.move(dx, dy)
                } else {
                    // HID wheel: positive = scroll up (content moves down).
                    scrollAccumulator += if (naturalScrolling) dy else -dy
                    val steps = (scrollAccumulator / pixelsPerScrollStep).toInt()
                    if (steps != 0) {
                        controller.scroll(steps)
                        scrollAccumulator -= steps * pixelsPerScrollStep
                    }
                }
            }
            MotionEvent.ACTION_UP -> {
                val isTap = travel < touchSlop && event.eventTime - downTimeMs <= tapTimeoutMs
                if (isTap) {
                    when (maxPointers) {
                        1 -> controller.click(MouseButton.LEFT)
                        2 -> controller.click(MouseButton.RIGHT)
                        else -> controller.click(MouseButton.MIDDLE)
                    }
                    v.performClick()
                }
            }
            MotionEvent.ACTION_CANCEL -> travel = Float.MAX_VALUE // never a tap
        }
        return true
    }

    // Re-anchor when fingers are added or lifted so the centroid jump is not sent as motion.
    private fun rebase(event: MotionEvent, excludeIndex: Int = -1) {
        val (x, y) = centroid(event, excludeIndex)
        lastX = x
        lastY = y
    }

    private fun centroid(event: MotionEvent, excludeIndex: Int = -1): Pair<Float, Float> {
        var sx = 0f
        var sy = 0f
        var n = 0
        for (i in 0 until event.pointerCount) {
            if (i == excludeIndex) continue
            sx += event.getX(i)
            sy += event.getY(i)
            n++
        }
        return if (n == 0) lastX to lastY else (sx / n) to (sy / n)
    }

    private companion object {
        const val TAP_EXTRA_MS = 100L
    }
}
