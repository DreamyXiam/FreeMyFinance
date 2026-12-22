package org.freemyfinance.free_my_finance

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock

/**
 * Low-power accelerometer state machine that detects flipping the phone
 * face-up -> face-down -> face-up within a configurable time window.
 */
class FlipGestureDetector(
    context: Context,
    private val onFlipTriggered: () -> Unit,
) : SensorEventListener {
    companion object {
        private const val FACE_UP_Z = 6.5f
        private const val FACE_DOWN_Z = -6.5f
        private const val MIN_GESTURE_MS = 500L
        private const val MAX_GESTURE_MS = 3_200L
        private const val COOLDOWN_MS = 3_500L
    }

    private enum class Phase { IDLE, SAW_UP, SAW_DOWN }

    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val accelerometer: Sensor? =
        sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    private var registered = false
    private var phase = Phase.IDLE
    private var firstUpAt = 0L
    private var lastTriggerAt = 0L

    fun start() {
        if (registered || accelerometer == null || sensorManager == null) return
        registered = sensorManager.registerListener(
            this,
            accelerometer,
            SensorManager.SENSOR_DELAY_NORMAL,
        )
    }

    fun stop() {
        if (!registered || sensorManager == null) return
        sensorManager.unregisterListener(this)
        registered = false
        phase = Phase.IDLE
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || event.values.size < 3) return
        val z = event.values[2]
        val now = SystemClock.elapsedRealtime()
        if (now - lastTriggerAt < COOLDOWN_MS) return

        when (phase) {
            Phase.IDLE -> {
                if (z >= FACE_UP_Z) {
                    phase = Phase.SAW_UP
                    firstUpAt = now
                }
            }
            Phase.SAW_UP -> {
                if (now - firstUpAt > MAX_GESTURE_MS) {
                    if (z >= FACE_UP_Z) {
                        firstUpAt = now
                    } else {
                        phase = Phase.IDLE
                    }
                    return
                }
                if (z <= FACE_DOWN_Z) {
                    phase = Phase.SAW_DOWN
                }
            }
            Phase.SAW_DOWN -> {
                if (now - firstUpAt > MAX_GESTURE_MS) {
                    phase = if (z >= FACE_UP_Z) {
                        firstUpAt = now
                        Phase.SAW_UP
                    } else {
                        Phase.IDLE
                    }
                    return
                }
                if (z >= FACE_UP_Z) {
                    val elapsed = now - firstUpAt
                    phase = Phase.IDLE
                    if (elapsed >= MIN_GESTURE_MS) {
                        lastTriggerAt = now
                        onFlipTriggered()
                    }
                }
            }
        }
    }
}
