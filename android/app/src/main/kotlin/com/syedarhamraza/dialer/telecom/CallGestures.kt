package com.syedarhamraza.dialer.telecom

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import kotlin.math.abs

/**
 * Pure gesture detector for incoming-call sensor triggers so gesture thresholds can be unit-tested
 * without hardware sensors.
 */
class CallGestureDetector(
    private val pocketThresholdCm: Float = 2.0f,
    private val holdForAnswerMs: Long = 450L,
) {
    private var sawFaceUp = false
    private var faceDownSamples = 0
    private var flipTriggered = false

    private var nearSinceMs: Long? = null
    private var raiseTriggered = false
    private var startedNear = false
    private var sawFar = false

    var isPocketCovered: Boolean = false
        private set

    fun reset() {
        sawFaceUp = false
        faceDownSamples = 0
        flipTriggered = false
        nearSinceMs = null
        raiseTriggered = false
        startedNear = false
        sawFar = false
        isPocketCovered = false
    }

    /** Feed accelerometer readings `(x, y, z)` in m/s^2. Returns true once when a flip face-down happens. */
    fun onAccelerometer(x: Float, y: Float, z: Float): Boolean {
        if (flipTriggered) return false
        if (z >= 6.0f && abs(x) < 6.0f && abs(y) < 6.0f) {
            sawFaceUp = true
            faceDownSamples = 0
            return false
        }
        if (sawFaceUp && z <= -6.0f && abs(x) < 6.0f && abs(y) < 6.0f) {
            faceDownSamples++
            if (faceDownSamples >= 2) {
                flipTriggered = true
                return true
            }
        } else if (z > -4.0f) {
            faceDownSamples = 0
        }
        return false
    }

    /**
     * Feed proximity sensor distance and current accelerometer Y axis (m/s^2).
     * Returns `(pocketStateChanged, raiseToAnswerTriggered)`.
     */
    fun onProximity(distanceCm: Float, uprightY: Float, nowMs: Long): Pair<Boolean, Boolean> {
        val near = distanceCm < pocketThresholdCm
        val changed = near != isPocketCovered
        isPocketCovered = near

        if (!near) {
            sawFar = true
            nearSinceMs = null
            return changed to false
        }
        if (!sawFar) {
            startedNear = true
        }
        if (raiseTriggered || startedNear && !sawFar) {
            return changed to false
        }
        if (abs(uprightY) >= 5.5f) {
            val started = nearSinceMs ?: nowMs.also { nearSinceMs = it }
            if (nowMs - started >= holdForAnswerMs) {
                raiseTriggered = true
                return changed to true
            }
        } else {
            nearSinceMs = null
        }
        return changed to false
    }
}

/**
 * Attaches [SensorManager] listeners ONLY while at least one call is ringing, and unregisters
 * immediately once ringing ends (0% battery impact at rest).
 */
class CallGestureMonitor(
    context: Context,
    private val handler: Handler,
    private val onFlipSilence: () -> Unit,
    private val onRaiseAnswer: () -> Unit,
    private val onPocketChanged: (Boolean) -> Unit,
) : SensorEventListener {
    private val sensors = context.getSystemService(SensorManager::class.java)
    private val accel = sensors?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private val prox = sensors?.getDefaultSensor(Sensor.TYPE_PROXIMITY)
    private val detector = CallGestureDetector(
        pocketThresholdCm = minOf(prox?.maximumRange ?: 2.0f, 2.0f),
    )

    private var active = false
    private var enableFlip = false
    private var enableRaise = false
    private var enablePocket = false
    private var lastY = 0f
    private var lastNearDistance = Float.MAX_VALUE
    private var nearCheck: Runnable? = null

    fun update(
        ringing: Boolean,
        flipToSilence: Boolean,
        raiseToAnswer: Boolean,
        pocketGuard: Boolean,
    ) {
        enableFlip = flipToSilence
        enableRaise = raiseToAnswer
        enablePocket = pocketGuard
        val needSensors = ringing && (flipToSilence || raiseToAnswer || pocketGuard)
        if (needSensors == active) {
            if (!needSensors) cancelTimer()
            return
        }
        if (needSensors) start() else stop()
    }

    private fun start() {
        val mgr = sensors ?: return
        detector.reset()
        lastY = 0f
        lastNearDistance = Float.MAX_VALUE
        active = true
        if ((enableFlip || enableRaise) && accel != null) {
            mgr.registerListener(this, accel, SensorManager.SENSOR_DELAY_UI, handler)
        }
        if ((enableRaise || enablePocket) && prox != null) {
            mgr.registerListener(this, prox, SensorManager.SENSOR_DELAY_UI, handler)
        }
    }

    fun stop() {
        if (!active) return
        active = false
        cancelTimer()
        sensors?.unregisterListener(this)
        if (detector.isPocketCovered) onPocketChanged(false)
        detector.reset()
    }

    private fun cancelTimer() {
        nearCheck?.let(handler::removeCallbacks)
        nearCheck = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (!active) return
        when (event.sensor.type) {
            Sensor.TYPE_ACCELEROMETER -> {
                val x = event.values[0]
                val y = event.values[1]
                val z = event.values[2]
                lastY = y
                if (enableFlip && detector.onAccelerometer(x, y, z)) {
                    onFlipSilence()
                }
            }
            Sensor.TYPE_PROXIMITY -> {
                lastNearDistance = event.values[0]
                evaluateProximity()
            }
        }
    }

    private fun evaluateProximity() {
        val now = android.os.SystemClock.uptimeMillis()
        val (pocketChanged, raiseTriggered) = detector.onProximity(lastNearDistance, lastY, now)
        if (pocketChanged && enablePocket) {
            onPocketChanged(detector.isPocketCovered)
        }
        if (enableRaise) {
            if (raiseTriggered) {
                cancelTimer()
                onRaiseAnswer()
            } else if (detector.isPocketCovered && nearCheck == null) {
                val check = Runnable {
                    nearCheck = null
                    if (active && detector.isPocketCovered) evaluateProximity()
                }
                nearCheck = check
                handler.postDelayed(check, 460L)
            } else if (!detector.isPocketCovered) {
                cancelTimer()
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
