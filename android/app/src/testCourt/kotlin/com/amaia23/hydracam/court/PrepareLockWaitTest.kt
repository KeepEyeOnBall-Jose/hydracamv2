package com.amaia23.hydracam.court

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** A `record.prepare` acks only after this session's 3A lock, or after [PREPARE_LOCK_WAIT_MS]. */
class PrepareLockWaitTest {
    private var nowMs = 1_000L
    private val slept = mutableListOf<Long>()
    private val sleep: (Long) -> Unit = { ms ->
        slept += ms
        nowMs += ms
    }

    @Test
    fun anAlreadyLockedCameraAcksAtOnce() {
        assertTrue(awaitLocked(nowMs, PREPARE_LOCK_WAIT_MS, { nowMs }, sleep) { true })
        assertEquals(emptyList<Long>(), slept)
    }

    @Test
    fun aColdCameraAcksWhenItLocks() {
        val start = nowMs
        // A cold S10e locked 1508 ms after opening (Court 2, 2026-12-08).
        assertTrue(awaitLocked(start, PREPARE_LOCK_WAIT_MS, { nowMs }, sleep) { nowMs - start >= 1_508 })
        assertEquals(1_550L, nowMs - start)
    }

    @Test
    fun aCameraThatNeverLocksAcksAtTheDeadline() {
        val start = nowMs
        assertFalse(awaitLocked(start, PREPARE_LOCK_WAIT_MS, { nowMs }, sleep) { false })
        assertEquals(PREPARE_LOCK_WAIT_MS, nowMs - start)
        assertTrue(slept.all { it == PREPARE_LOCK_POLL_MS })
    }

    @Test
    fun theWaitStaysInsideK2sAckTimeout() {
        // K2's commandTimeoutMs is 5000; opening the camera comes out of the same budget.
        assertTrue(PREPARE_LOCK_WAIT_MS < 5_000L)
    }
}
