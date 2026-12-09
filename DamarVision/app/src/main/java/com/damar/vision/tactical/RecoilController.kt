package com.damar.vision.tactical

import kotlin.math.min

/** Describes one weapon's recoil compensation parameters. */
data class WeaponProfile(
    val name: String,
    /** Pixels to pull down per tick (before strength multiplier). */
    val pullDownPerTick: Float,
    /** Pixels horizontal drift per tick (positive = right). */
    val horizontalDrift: Float,
    /** Time in ms to ramp from 0→full compensation. */
    val rampUpMs: Long,
    /** Tick interval in ms. */
    val tickRateMs: Long,
)

/**
 * Auto-Weapon Recoil Compensation controller.
 *
 * Call [setFiring] when the weapon starts or stops firing (driven by
 * [SpatialAudioRadar.state].isFiringDetected or a manual trigger).
 * Call [tick] from the aim loop to get the (dx, dy) compensation delta
 * to merge with aim movement before sending to the HID bridge.
 *
 * All mutable state accessed from both the UI thread and the inference
 * thread is marked @Volatile.
 */
class RecoilController {

    companion object {
        val PROFILES = listOf(
            WeaponProfile("Off",        0.0f,  0.0f,    0L,  50L),
            WeaponProfile("Light SMG",  1.5f,  0.0f,  150L,  40L),
            WeaponProfile("Medium AR",  2.5f,  0.1f,  200L,  50L),
            WeaponProfile("Heavy AR",   3.8f,  0.2f,  300L,  50L),
            WeaponProfile("Custom",     2.0f,  0.0f,  200L,  50L),
        )

        fun profileByName(name: String): WeaponProfile =
            PROFILES.firstOrNull { it.name == name } ?: PROFILES[2]  // default: Medium AR
    }

    @Volatile var enabled     = false
    @Volatile var profileName = "Medium AR"
    @Volatile var strength    = 1.0f

    // ── State ─────────────────────────────────────────────────────────────────

    @Volatile private var isFiring      = false
    @Volatile private var firingStartMs = 0L

    // Fractional accumulator for sub-pixel precision
    private var accumX = 0f
    private var accumY = 0f
    private var lastTickMs = 0L

    // ── Public API ────────────────────────────────────────────────────────────

    fun setFiring(firing: Boolean) {
        if (firing && !isFiring) {
            firingStartMs = System.currentTimeMillis()
            accumX = 0f; accumY = 0f
        }
        isFiring = firing
    }

    /**
     * Returns the (dx, dy) mouse-delta compensation to add to the aim movement.
     * Must be called once per aim-loop tick regardless of whether a target exists.
     */
    fun tick(): Pair<Float, Float> {
        if (!enabled || !isFiring) {
            if (!isFiring) { accumX = 0f; accumY = 0f }
            return Pair(0f, 0f)
        }

        val profile = profileByName(profileName)
        if (profile.pullDownPerTick == 0f) return Pair(0f, 0f)

        val now = System.currentTimeMillis()
        // Throttle: only apply when enough time has elapsed since last tick
        if (now - lastTickMs < profile.tickRateMs) return Pair(0f, 0f)
        lastTickMs = now

        // Ramp-up factor: 0→1 over rampUpMs
        val elapsed = now - firingStartMs
        val ramp = if (profile.rampUpMs > 0L) {
            (elapsed.toFloat() / profile.rampUpMs).coerceIn(0f, 1f)
        } else 1f

        val str = strength.coerceIn(0f, 2f)

        // dy is negative (up) to counteract muzzle climb
        accumY += -profile.pullDownPerTick * ramp * str
        accumX +=  profile.horizontalDrift  * ramp * str

        // Extract integer delta, keep fractional remainder
        val dx = accumX.toInt().toFloat(); accumX -= dx
        val dy = accumY.toInt().toFloat(); accumY -= dy

        return Pair(dx, dy)
    }

    fun reset() {
        isFiring = false; accumX = 0f; accumY = 0f; lastTickMs = 0L
    }
}
