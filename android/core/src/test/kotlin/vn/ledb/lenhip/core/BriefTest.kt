package vn.ledb.lenhip.core

import kotlin.test.Test
import kotlin.test.assertEquals

class BriefTest {
    private val zone = "Asia/Ho_Chi_Minh"

    private fun days(sleepToday: Boolean, stepsYesterday: Long?): HealthDays {
        val records = if (sleepToday) listOf(
            SleepRecord.Ios("a", "watch", "asleepCore", "2026-11-10T16:00:00.000Z", "2026-11-10T23:30:00.000Z"),
        ) else emptyList()
        val steps = listOf(StepsDay("2026-11-10", stepsYesterday, "PLATFORM_AGGREGATE"))
        return Sleep.computeHealthDays(SleepInput(zone, "2026-11-11T01:00:00.000Z", null, 0, records, steps))
    }

    @Test
    fun data() {
        val b = Brief.health(Availability.AVAILABLE, Access.ENABLED, Access.ENABLED, days(true, 6012))
        assertEquals(BriefLine(LineState.DATA, 27000), b.sleep)
        assertEquals(BriefLine(LineState.DATA, 6012), b.steps)
        assertEquals("2026-11-11", b.today)
        assertEquals(true, b.sourceNeedsConfirmation)
    }

    @Test
    fun zeroStepsIsDataNullIsMissing() {
        assertEquals(BriefLine(LineState.DATA, 0), Brief.health(Availability.AVAILABLE, Access.ENABLED, Access.ENABLED, days(false, 0)).steps)
        val b = Brief.health(Availability.AVAILABLE, Access.ENABLED, Access.ENABLED, days(false, null))
        assertEquals(LineState.MISSING, b.steps.state)
        assertEquals(LineState.MISSING, b.sleep.state)
    }

    @Test
    fun offRevokedUnavailable() {
        val d = days(true, 10)
        val b = Brief.health(Availability.AVAILABLE, Access.NOT_ENABLED, Access.REVOKED, d)
        assertEquals(LineState.OFF, b.sleep.state)
        assertEquals(LineState.REVOKED, b.steps.state)
        assertEquals(false, b.sourceNeedsConfirmation)
        val u = Brief.health(Availability.PROFILE_UNSUPPORTED, Access.ENABLED, Access.ENABLED, d)
        assertEquals(LineState.UNAVAILABLE, u.sleep.state)
        assertEquals(LineState.UNAVAILABLE, Brief.health(Availability.AVAILABLE, Access.ENABLED, Access.ENABLED, null).steps.state)
    }

    @Test
    fun revisionCounter() {
        val c = RevisionCounter()
        val r = listOf<SleepRecord>(SleepRecord.Ios("a", "w", "asleepCore", "2026-11-10T16:00:00Z", "2026-11-10T23:00:00Z"))
        assertEquals(0, c.next(r, emptyList(), null))
        assertEquals(0, c.next(r, emptyList(), null))
        assertEquals(1, c.next(emptyList(), emptyList(), null))
        assertEquals(2, c.next(emptyList(), emptyList(), "w"))
    }
}
