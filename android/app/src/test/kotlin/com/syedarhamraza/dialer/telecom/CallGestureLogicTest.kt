package com.syedarhamraza.dialer.telecom

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CallGestureLogicTest {
    @Test
    fun flipToSilenceRequiresFaceUpThenTwoFaceDownSamples() {
        val detector = CallGestureDetector()
        assertFalse(detector.onAccelerometer(0f, 0f, -9.8f))
        assertFalse(detector.onAccelerometer(0f, 0f, 9.8f))
        assertFalse(detector.onAccelerometer(0f, 0f, -9.8f))
        assertTrue(detector.onAccelerometer(0f, 0f, -9.8f))
        // Triggers once per ring session until reset.
        assertFalse(detector.onAccelerometer(0f, 0f, -9.8f))
    }

    @Test
    fun pocketGuardBlocksWhenStartedCoveredAndClearsWhenUncovered() {
        val detector = CallGestureDetector(pocketThresholdCm = 2.0f, holdForAnswerMs = 450L)
        val (changed1, raise1) = detector.onProximity(0.0f, 8.5f, 1000L)
        assertTrue(changed1)
        assertTrue(detector.isPocketCovered)
        // Covered at pickup must never trigger raise-to-ear answer.
        assertFalse(raise1)
        val (_, raiseLater) = detector.onProximity(0.0f, 8.5f, 2000L)
        assertFalse(raiseLater)

        val (changed2, _) = detector.onProximity(5.0f, 8.5f, 2100L)
        assertTrue(changed2)
        assertFalse(detector.isPocketCovered)
    }

    @Test
    fun raiseToEarTriggersAfterUprightHoldFromFarState() {
        val detector = CallGestureDetector(pocketThresholdCm = 2.0f, holdForAnswerMs = 450L)
        assertEquals(false to false, detector.onProximity(5.0f, 1.0f, 100L))
        assertEquals(true to false, detector.onProximity(0.0f, 7.5f, 1000L))
        assertEquals(false to true, detector.onProximity(0.0f, 7.5f, 1500L))
    }
}
