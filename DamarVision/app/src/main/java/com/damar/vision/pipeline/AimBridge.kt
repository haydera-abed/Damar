package com.damar.vision.pipeline

import com.damar.hidcontroller.HidMouseController
import com.damar.hidcontroller.MouseButton
import com.damar.vision.detector.DetectionOutput

data class AimConfig(
    val enabled: Boolean = false,
    val triggerbotEnabled: Boolean = false,
    val aimYOffsetRatio: Float = 0.25f, // 0.25 = الثلث العلوي للهدف
)

class AimBridge(
    private val hidController: HidMouseController
) {
    @Volatile
    var config: AimConfig = AimConfig()

    fun onDetection(output: DetectionOutput) {
        val cfg = config
        if (!cfg.enabled) return

        val target = output.primary ?: return
        val roiCenterX = output.imageWidth * 0.5f
        val roiCenterY = output.imageHeight * 0.5f

        val targetAimY = target.top + (target.height * cfg.aimYOffsetRatio)
        val dx = target.centerX - roiCenterX
        val dy = targetAimY - roiCenterY

        hidController.move(dx, dy)

        if (cfg.triggerbotEnabled) {
            val isInsideBox = roiCenterX in target.left..target.right &&
                              roiCenterY in target.top..target.bottom
            if (isInsideBox) {
                hidController.click(MouseButton.LEFT)
            }
        }
    }
}
