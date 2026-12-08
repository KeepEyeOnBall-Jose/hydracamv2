package com.amaia23.hydracam.court

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PtsClockTest {
    private var realtimeUs = 50_000_000L
    private var monotonicUs = 900_000_000L

    private fun clock(useRealtime: Boolean) = PtsClock(
        useRealtime = useRealtime,
        realtimeUs = { realtimeUs },
        monotonicUs = { monotonicUs },
        wallMs = { 1_700_000_000_000L },
    )

    @Test
    fun firstFrameOnTheOtherClockSwitchesOnce() {
        val clock = clock(useRealtime = true)
        assertEquals(realtimeUs, clock.nowUs())

        assertTrue(clock.check(monotonicUs - 30_000))
        assertEquals(monotonicUs, clock.nowUs())
        // Only the first frame decides.
        assertFalse(clock.check(realtimeUs))
        assertEquals(monotonicUs, clock.nowUs())
    }

    @Test
    fun firstFrameOnTheExpectedClockKeepsIt() {
        val realtime = clock(useRealtime = true)
        assertFalse(realtime.check(realtimeUs - 30_000))
        assertEquals(realtimeUs, realtime.nowUs())

        val monotonic = clock(useRealtime = false)
        assertFalse(monotonic.check(monotonicUs - 30_000))
        assertEquals(monotonicUs, monotonic.nowUs())
    }

    /** Court 2 S20 FE 5G, 2026-12-08: GL-fanout proxy on BOOTTIME, direct 4K master on MONOTONIC, 63 s apart. */
    @Test
    fun aSecondEncoderOnTheOtherClockIsMappedOntoTheChosenOne() {
        realtimeUs = 1_458_815_000_000L
        monotonicUs = 1_458_751_950_000L
        val clock = clock(useRealtime = true)
        val proxyPts = realtimeUs - 30_000
        assertFalse(clock.check(proxyPts))
        val proxyOnRealtime = clock.clockOf(proxyPts)
        assertEquals(proxyPts, clock.toChosen(proxyPts, proxyOnRealtime))

        val masterOnRealtime = clock.clockOf(monotonicUs - 120_000)
        assertFalse(masterOnRealtime)
        assertEquals(realtimeUs - 120_000, clock.toChosen(monotonicUs - 120_000, masterOnRealtime))
        // Later frames keep the first frame's verdict and follow the live gap.
        realtimeUs += 6_000_000
        monotonicUs += 6_000_000
        assertEquals(realtimeUs - 90_000, clock.toChosen(monotonicUs - 90_000, masterOnRealtime))
    }

    @Test
    fun aSmallClockGapNeverShiftsAnEncoder() {
        realtimeUs = 900_400_000L
        monotonicUs = 900_000_000L
        val clock = clock(useRealtime = true)
        assertFalse(clock.check(realtimeUs - 30_000))
        // 400 ms apart: a lagging 4K encoder's pts can sit nearer the wrong clock.
        val laggingPts = realtimeUs - 350_000
        val verdict = clock.clockOf(laggingPts)
        assertTrue(verdict)
        assertEquals(laggingPts, clock.toChosen(laggingPts, verdict))
    }

    @Test
    fun wallTimeOfAPtsIsNowMinusItsAge() {
        val clock = clock(useRealtime = true)

        assertEquals(1_700_000_000_000L - 250, clock.wallMsFor(realtimeUs - 250_000))
    }
}
