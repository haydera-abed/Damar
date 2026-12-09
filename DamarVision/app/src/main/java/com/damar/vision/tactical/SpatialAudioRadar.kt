package com.damar.vision.tactical

import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.min
import kotlin.math.sqrt

/** A single detected audio event: directional blip with optional gunshot flag. */
data class AudioBlip(
    val azimuthDeg: Float,          // -90° (left) .. +90° (right)
    val intensity: Float,           // 0..1
    val isGunshot: Boolean,
    val timestampMs: Long,
)

/** Snapshot of the radar at any moment. */
data class AudioRadarState(
    val blips: List<AudioBlip> = emptyList(),
    val isFiringDetected: Boolean = false,
)

/**
 * Stereo Audio Direction Estimator (Audio ESP).
 *
 * Uses ILD (Interaural Level Difference) + ITD (short cross-correlation) to
 * estimate the azimuth of sounds in footstep (150–1200 Hz) and gunshot
 * (1200–6000 Hz) bands. Runs on a background coroutine; if the
 * RECORD_AUDIO permission is absent the coroutine exits silently and the
 * StateFlow stays at [AudioRadarState].
 */
class SpatialAudioRadar {

    @Volatile var sensitivity = 0.5f

    private val _state = MutableStateFlow(AudioRadarState())
    val state: StateFlow<AudioRadarState> = _state.asStateFlow()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var job: Job? = null

    companion object {
        const val SAMPLE_RATE = 44100
        const val WINDOW_MS   = 20
        const val WINDOW_SAMPLES = SAMPLE_RATE * WINDOW_MS / 1000  // 882 samples
        const val MAX_LAG     = 15
        const val BLIP_DECAY_MS = 1500L

        // 1-pole IIR coefficients pre-computed for two bands
        // High-pass RC at 150 Hz: α = RC/(RC+dt), RC = 1/(2π×150), dt = 1/44100
        private const val HP_ALPHA  = 0.9786f
        // Low-pass RC at 1200 Hz: β = dt/(RC+dt)
        private const val LP_FOOT_B = 0.1461f
        // Low-pass RC at 6000 Hz: β for gunshot band
        private const val LP_GUN_B  = 0.4612f
    }

    fun start() {
        if (job?.isActive == true) return
        job = scope.launch { runCapture() }
    }

    fun stop() {
        job?.cancel()
        job = null
        _state.value = AudioRadarState()
    }

    fun release() {
        stop()
        scope.coroutineContext[Job]?.cancel()
    }

    // ── Capture loop ──────────────────────────────────────────────────────────

    private suspend fun runCapture() {
        val bufSize = maxOf(
            AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_STEREO, AudioFormat.ENCODING_PCM_16BIT),
            WINDOW_SAMPLES * 2 * 2  // stereo × 2 bytes/sample
        )
        val record = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_STEREO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufSize,
            ).also { if (it.state != AudioRecord.STATE_INITIALIZED) throw IllegalStateException("AudioRecord init failed") }
        } catch (e: SecurityException) {
            return   // RECORD_AUDIO not granted — exit silently
        } catch (e: IllegalStateException) {
            return
        }

        record.startRecording()

        val raw     = ShortArray(WINDOW_SAMPLES * 2)  // interleaved L/R
        val left    = FloatArray(WINDOW_SAMPLES)
        val right   = FloatArray(WINDOW_SAMPLES)

        // IIR filter states per channel per band
        var hpL1 = 0f; var hpL2 = 0f
        var hpR1 = 0f; var hpR2 = 0f
        var lpFL1 = 0f; var lpFL2 = 0f
        var lpFL3 = 0f; var lpFL4 = 0f   // 2-pole for each of footstep/gun bands
        var lpFR1 = 0f; var lpFR2 = 0f; var lpFR3 = 0f; var lpFR4 = 0f
        var lpGL1 = 0f; var lpGL2 = 0f; var lpGR1 = 0f; var lpGR2 = 0f

        // Baseline for gunshot detection (exponential moving average of foot energy)
        var baseline = 1e-6f
        val activeBlips = mutableListOf<AudioBlip>()

        try {
            while (currentCoroutineContext().isActive) {
                val read = record.read(raw, 0, raw.size)
                if (read <= 0) { delay(5); continue }

                val n = min(read / 2, WINDOW_SAMPLES)

                // De-interleave + normalise to [-1,+1]
                for (i in 0 until n) {
                    left[i]  = raw[i * 2]     / 32768f
                    right[i] = raw[i * 2 + 1] / 32768f
                }

                // ── Footstep band (HP@150 → LP@1200) ─────────────────────────
                var footEnergyL = 0f; var footEnergyR = 0f
                for (i in 0 until n) {
                    // 1-pole high-pass
                    val hpLi = HP_ALPHA * (hpL1 + left[i]  - (if (i == 0) 0f else left[i - 1]))
                    val hpRi = HP_ALPHA * (hpR1 + right[i] - (if (i == 0) 0f else right[i - 1]))
                    hpL1 = hpLi; hpR1 = hpRi
                    // 1-pole low-pass
                    lpFL1 = lpFL1 + LP_FOOT_B * (hpLi - lpFL1)
                    lpFL2 = lpFL2 + LP_FOOT_B * (lpFL1 - lpFL2)   // 2nd stage
                    lpFR1 = lpFR1 + LP_FOOT_B * (hpRi - lpFR1)
                    lpFR2 = lpFR2 + LP_FOOT_B * (lpFR1 - lpFR2)
                    footEnergyL += lpFL2 * lpFL2
                    footEnergyR += lpFR2 * lpFR2
                }

                // ── Gunshot band (HP@1200 → LP@6000) ─────────────────────────
                var gunEnergyL = 0f; var gunEnergyR = 0f
                for (i in 0 until n) {
                    val hpLi = HP_ALPHA * (hpL2 + left[i]  - (if (i == 0) 0f else left[i - 1]))
                    val hpRi = HP_ALPHA * (hpR2 + right[i] - (if (i == 0) 0f else right[i - 1]))
                    hpL2 = hpLi; hpR2 = hpRi
                    lpGL1 = lpGL1 + LP_GUN_B * (hpLi - lpGL1)
                    lpGL2 = lpGL2 + LP_GUN_B * (lpGL1 - lpGL2)
                    lpGR1 = lpGR1 + LP_GUN_B * (hpRi - lpGR1)
                    lpGR2 = lpGR2 + LP_GUN_B * (lpGR1 - lpGR2)
                    gunEnergyL += lpGL2 * lpGL2
                    gunEnergyR += lpGR2 * lpGR2
                }

                footEnergyL /= n; footEnergyR /= n
                gunEnergyL  /= n; gunEnergyR  /= n

                val totalFoot = footEnergyL + footEnergyR + 1e-9f
                val totalGun  = gunEnergyL  + gunEnergyR  + 1e-9f

                // ── ILD (Interaural Level Difference) ─────────────────────────
                val ildFoot = (footEnergyR - footEnergyL) / totalFoot   // -1..+1
                val ildGun  = (gunEnergyR  - gunEnergyL ) / totalGun

                // ── ITD via cross-correlation (footstep band) ─────────────────
                val itdSamples = crossCorrelate(left, right, n, MAX_LAG)
                // Convert lag to azimuth: 1 sample at 44100 Hz ≈ 22µs → ~3° per sample at 1.5°/µs
                val itdDeg = itdSamples * 2.0f

                // ── Combined azimuth ──────────────────────────────────────────
                val azimuthFoot = (ildFoot * 60f + itdDeg * 30f).coerceIn(-90f, 90f)
                val azimuthGun  = (ildGun  * 60f + itdDeg * 30f).coerceIn(-90f, 90f)

                val minThr = 0.0001f * (1.5f - sensitivity.coerceIn(0f, 1f))

                // ── Gunshot detection ─────────────────────────────────────────
                baseline = baseline * 0.95f + totalFoot * 0.05f
                val isGunshot = totalGun > baseline * 4f && totalGun > minThr * 2f

                // ── Emit blips ────────────────────────────────────────────────
                val now = System.currentTimeMillis()
                if (totalFoot > minThr || isGunshot) {
                    val intensity = (sqrt(if (isGunshot) totalGun else totalFoot) * 50f).coerceIn(0f, 1f)
                    activeBlips.add(
                        AudioBlip(
                            azimuthDeg = if (isGunshot) azimuthGun else azimuthFoot,
                            intensity  = intensity,
                            isGunshot  = isGunshot,
                            timestampMs = now,
                        )
                    )
                }

                // Decay old blips
                activeBlips.removeAll { now - it.timestampMs > BLIP_DECAY_MS }

                _state.value = AudioRadarState(
                    blips = activeBlips.toList(),
                    isFiringDetected = isGunshot || activeBlips.any { it.isGunshot },
                )
            }
        } finally {
            record.stop()
            record.release()
        }
    }

    // ── DSP helpers ───────────────────────────────────────────────────────────

    /**
     * Returns the lag (in samples) where cross-correlation is maximised.
     * Positive lag → right channel leads → source is to the right.
     */
    private fun crossCorrelate(left: FloatArray, right: FloatArray, n: Int, maxLag: Int): Float {
        var bestLag = 0; var bestCorr = Float.MIN_VALUE
        val limit = min(n, 256)   // cap to 256 samples for speed
        for (lag in -maxLag..maxLag) {
            var corr = 0f
            for (i in 0 until limit) {
                val j = i + lag
                if (j < 0 || j >= limit) continue
                corr += left[i] * right[j]
            }
            if (corr > bestCorr) { bestCorr = corr; bestLag = lag }
        }
        return bestLag.toFloat()
    }
}
