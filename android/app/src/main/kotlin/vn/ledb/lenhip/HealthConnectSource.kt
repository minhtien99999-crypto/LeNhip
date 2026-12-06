package vn.ledb.lenhip

import android.content.Context
import android.os.UserManager
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import java.time.Instant
import java.time.LocalDateTime
import java.time.Period
import java.time.ZoneId
import vn.ledb.lenhip.core.Availability
import vn.ledb.lenhip.core.HealthSource
import vn.ledb.lenhip.core.HealthType
import vn.ledb.lenhip.core.Json
import vn.ledb.lenhip.core.RevisionCounter
import vn.ledb.lenhip.core.SleepInput
import vn.ledb.lenhip.core.SleepRecord
import vn.ledb.lenhip.core.StepsDay
import vn.ledb.lenhip.core.Zone

/**
 * HealthSource trên Health Connect (LNH-D02). Chỉ đọc, chỉ khi app ở foreground, chỉ cửa sổ 8 ngày local.
 * Bước chân dùng aggregate theo ngày của nền tảng để không cộng trùng nguồn (SRS V1.1 §06); giấc ngủ đọc SleepSessionRecord thô và
 * tính bằng LNH-SLEEP-1 chung. Không ghi gì về máy chủ; SharedPreferences chỉ giữ lựa chọn và dấu vân tay revision.
 */
class HealthConnectSource(private val context: Context, private val prefs: LocalPrefs) : HealthSource {
    private val client by lazy { HealthConnectClient.getOrCreate(context) }

    override suspend fun availability(): Availability {
        val um = context.getSystemService(UserManager::class.java)
        if (um?.isManagedProfile == true) return Availability.PROFILE_UNSUPPORTED
        return when (HealthConnectClient.getSdkStatus(context)) {
            HealthConnectClient.SDK_AVAILABLE -> Availability.AVAILABLE
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> Availability.UPDATE_REQUIRED
            HealthConnectClient.SDK_UNAVAILABLE -> Availability.OS_UNSUPPORTED
            else -> Availability.UNKNOWN
        }
    }

    /** Loại đã được cấp quyền đọc; Health Connect cho biết chắc, khác HealthKit. */
    override suspend fun grantedTypes(): Set<HealthType> {
        val granted = client.permissionController.getGrantedPermissions()
        return HealthType.entries.filter { permission(it) in granted }.toSet()
    }

    override suspend fun readWindow(analysisZone: String, nowMs: Long, types: Set<HealthType>): SleepInput {
        val zone = ZoneId.of(analysisZone)
        val today = Zone.localDate(nowMs, analysisZone)
        val now = Instant.ofEpochMilli(nowMs)
        val records = if (HealthType.SLEEP in types) readSleep(Zone.parseDate(Zone.addDays(today, -8)).atStartOfDay(zone).toInstant(), now) else emptyList()
        val steps = if (HealthType.STEPS in types) readSteps(Zone.parseDate(Zone.addDays(today, -7)).atStartOfDay(), LocalDateTime.ofInstant(now, zone)) else emptyList()
        val selected = prefs.selectedSource
        val counter = RevisionCounter(prefs.revision, prefs.fingerprint)
        val revision = counter.next(records, steps, selected)
        val (r, fp) = counter.state()
        prefs.revision = r
        prefs.fingerprint = fp
        return SleepInput(analysisZone, Zone.iso(nowMs), selected, revision, records, steps)
    }

    private suspend fun readSleep(from: Instant, to: Instant): List<SleepRecord> {
        val out = ArrayList<SleepRecord>()
        var token: String? = null
        do {
            val res = client.readRecords(ReadRecordsRequest(SleepSessionRecord::class, TimeRangeFilter.between(from, to), pageToken = token))
            for (s in res.records) {
                out.add(
                    SleepRecord.AndroidSession(
                        id = s.metadata.id,
                        source = s.metadata.dataOrigin.packageName,
                        start = Zone.iso(s.startTime.toEpochMilli()),
                        end = Zone.iso(s.endTime.toEpochMilli()),
                        stages = s.stages.map { SleepRecord.Stage(stageName(it.stage), Zone.iso(it.startTime.toEpochMilli()), Zone.iso(it.endTime.toEpochMilli())) },
                    )
                )
            }
            token = res.pageToken?.takeIf { it.isNotEmpty() }
        } while (token != null)
        return out
    }

    private suspend fun readSteps(from: LocalDateTime, to: LocalDateTime): List<StepsDay> =
        client.aggregateGroupByPeriod(
            AggregateGroupByPeriodRequest(setOf(StepsRecord.COUNT_TOTAL), TimeRangeFilter.between(from, to), Period.ofDays(1)),
        ).map { g ->
            // null hay không có mẫu giữ là thiếu; 0 có provenance là quan sát (SRS V1.1 §06).
            val count = g.result[StepsRecord.COUNT_TOTAL]
            StepsDay(g.startTime.toLocalDate().toString(), count, if (count != null) "PLATFORM_AGGREGATE" else null)
        }

    override suspend fun refreshAndInvalidate() {
        // Bản đầu không có cache số liệu: mỗi lần mở đều đọc lại cả cửa sổ, nên chỉ cần quên dấu vân tay để tăng revision.
        prefs.fingerprint = null
    }

    override fun exportLocalData(): Json = prefs.export()

    override fun eraseCache() = prefs.erase()

    companion object {
        fun permission(type: HealthType): String = when (type) {
            HealthType.STEPS -> HealthPermission.getReadPermission(StepsRecord::class)
            HealthType.SLEEP -> HealthPermission.getReadPermission(SleepSessionRecord::class)
        }

        fun stageName(stage: Int): String = when (stage) {
            SleepSessionRecord.STAGE_TYPE_AWAKE -> "AWAKE"
            SleepSessionRecord.STAGE_TYPE_SLEEPING -> "SLEEPING"
            SleepSessionRecord.STAGE_TYPE_OUT_OF_BED -> "OUT_OF_BED"
            SleepSessionRecord.STAGE_TYPE_LIGHT -> "LIGHT"
            SleepSessionRecord.STAGE_TYPE_DEEP -> "DEEP"
            SleepSessionRecord.STAGE_TYPE_REM -> "REM"
            SleepSessionRecord.STAGE_TYPE_AWAKE_IN_BED -> "AWAKE_IN_BED"
            SleepSessionRecord.STAGE_TYPE_UNKNOWN -> "UNKNOWN"
            else -> "STAGE_$stage" // giá trị mới của nền tảng: LNH-SLEEP-1 gắn cờ UNKNOWN_VALUE, không đoán
        }
    }
}
