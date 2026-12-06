package vn.ledb.lenhip.core

import kotlin.math.floor
import kotlin.math.max

/*
 * LNH-SLEEP-1 trên Android: bản port từng dòng của web/shared/sleep.js (bản tham chiếu). Kết quả phải trùng từng trường với
 * contracts/fixtures/sleep/S01–S16.json; kiểm ở SleepFixtureTest. Không đổi quy tắc ở đây mà không đổi bản tham chiếu,
 * fixture và algorithm_version cùng lúc.
 *
 * Quy tắc (LNH-T07 đến LNH-T10): mốc thời gian là mili giây UTC, khoảng nửa mở [start, end); một nguồn, không gộp; hợp asleep,
 * trừ awake cùng nguồn (inBed không trừ); episode gom khối cách nhau ≤ 90 phút, thuộc ngày local chứa thời điểm kết thúc;
 * episode > 24 giờ là lỗi dữ liệu; episode chính dài nhất (hòa: kết thúc muộn hơn); trung bình cần ≥ 4 trong 7 ngày đã kết thúc.
 */

const val ALGORITHM_VERSION = "LNH-SLEEP-1"
const val EPISODE_GAP_MS = 90L * 60_000L
const val MAX_EPISODE_MS = 24L * 3_600_000L
const val COMPLETED_DAYS = 7
const val MIN_OBSERVED_DAYS = 4

private val IOS_ASLEEP = setOf("asleepUnspecified", "asleepCore", "asleepDeep", "asleepREM")
private val IOS_AWAKE = setOf("awake")
private val IOS_IGNORED = setOf("inBed")
private val ANDROID_ASLEEP = setOf("SLEEPING", "LIGHT", "DEEP", "REM")
private val ANDROID_AWAKE = setOf("AWAKE", "AWAKE_IN_BED", "OUT_OF_BED")
private val ANDROID_IGNORED = setOf("UNKNOWN")

/** Bản ghi giấc ngủ thô từ nguồn của hệ điều hành. Thời điểm là chuỗi RFC 3339 như trong fixture. */
sealed class SleepRecord {
    abstract val id: String
    abstract val source: String

    /** Mẫu HKCategoryTypeIdentifier.sleepAnalysis; value là tên của HKCategoryValueSleepAnalysis. */
    data class Ios(override val id: String, override val source: String, val value: String, val start: String, val end: String) : SleepRecord()

    /** SleepSessionRecord của Health Connect; stage là tên hằng STAGE_TYPE_* bỏ tiền tố. */
    data class AndroidSession(
        override val id: String, override val source: String, val start: String, val end: String, val stages: List<Stage> = emptyList(),
    ) : SleepRecord()

    /** Bản ghi có platform hoặc type lạ (chỉ gặp khi đọc từ JSON): bị bỏ với cờ UNKNOWN_PLATFORM. */
    data class Unknown(override val id: String, override val source: String) : SleepRecord()

    data class Stage(val stage: String, val start: String, val end: String)
}

/** Bước chân theo ngày local. count null là thiếu; 0 chỉ là quan sát khi có provenance. */
data class StepsDay(val localDate: String, val count: Long?, val provenance: String?)

data class SleepInput(
    val analysisZone: String,
    val now: String,
    val selectedSource: String?,
    val sourceRevision: Long,
    val records: List<SleepRecord>,
    val steps: List<StepsDay> = emptyList(),
)

data class Flag(val record: String, val code: String)

enum class Selection { USER, MOST_RECENT_NEEDS_CONFIRMATION, NONE }
data class SourceChoice(val id: String?, val selection: Selection)

enum class SourceStatus { OBSERVED, DATA_ERROR, DURATION_UNKNOWN, MISSING }

data class HealthDay(
    val localDate: String,
    val zone: String,
    val sourceStatus: SourceStatus,
    val steps: Long?,
    val sleepSeconds: Long?,
    val coverageDays: Int,
    val computedAt: String,
    val algorithmVersion: String,
    val sourceRevision: Long,
    val complete: Boolean,
)

enum class EpisodeRole { MAIN, SECONDARY, ERROR }

data class EpisodeRow(
    val localDate: String, val role: EpisodeRole, val start: String, val end: String, val asleepSeconds: Long, val error: String?,
)

data class HealthSummary(
    val today: String,
    val completedDays: Int,
    val sleepObservedDays: Int,
    val sleepAverageSeconds: Long?,
    val stepsObservedDays: Int,
    val stepsAverage: Long?,
)

data class HealthDays(
    val algorithmVersion: String,
    val analysisZone: String,
    val computedAt: String,
    val sourceRevision: Long,
    val source: SourceChoice,
    val cacheKey: String,
    val days: List<HealthDay>,
    val episodes: List<EpisodeRow>,
    val summary: HealthSummary,
    val flags: List<Flag>,
) {
    /** Cùng dạng JSON với kết quả của computeHealthDays() trong sleep.js (tên trường snake_case). */
    fun toJson(): Json = Json.obj(
        "algorithm_version" to Json.of(algorithmVersion),
        "analysis_zone" to Json.of(analysisZone),
        "computed_at" to Json.of(computedAt),
        "source_revision" to Json.of(sourceRevision),
        "source" to Json.obj("id" to Json.of(source.id), "selection" to Json.of(source.selection.name)),
        "cache_key" to Json.of(cacheKey),
        "days" to Json.Arr(days.map {
            Json.obj(
                "local_date" to Json.of(it.localDate), "zone" to Json.of(it.zone), "source_status" to Json.of(it.sourceStatus.name),
                "steps" to Json.of(it.steps), "sleep_seconds" to Json.of(it.sleepSeconds), "coverage_days" to Json.of(it.coverageDays),
                "computed_at" to Json.of(it.computedAt), "algorithm_version" to Json.of(it.algorithmVersion),
                "source_revision" to Json.of(it.sourceRevision), "complete" to Json.of(it.complete),
            )
        }),
        "episodes" to Json.Arr(episodes.map {
            Json.obj(
                "local_date" to Json.of(it.localDate), "role" to Json.of(it.role.name), "start" to Json.of(it.start),
                "end" to Json.of(it.end), "asleep_seconds" to Json.of(it.asleepSeconds), "error" to Json.of(it.error),
            )
        }),
        "summary" to Json.obj(
            "today" to Json.of(summary.today), "completed_days" to Json.of(summary.completedDays),
            "sleep_observed_days" to Json.of(summary.sleepObservedDays), "sleep_average_seconds" to Json.of(summary.sleepAverageSeconds),
            "steps_observed_days" to Json.of(summary.stepsObservedDays), "steps_average" to Json.of(summary.stepsAverage),
        ),
        "flags" to Json.Arr(flags.map { Json.obj("record" to Json.of(it.record), "code" to Json.of(it.code)) }),
    )
}

private typealias Span = LongArray // [start, end)

private class Spans {
    val asleep = ArrayList<Span>()
    val awake = ArrayList<Span>()
    val stageless = ArrayList<Span>()
}

private class Episode(val start: Long, var end: Long, var asleep: Long) {
    var date = ""
    var error: String? = null
}

object Sleep {
    private fun union(spans: List<Span>): List<Span> {
        val sorted = spans.sortedWith(compareBy<Span>({ it[0] }, { it[1] }))
        val out = ArrayList<Span>()
        for (sp in sorted) {
            val last = out.lastOrNull()
            if (last != null && sp[0] <= last[1]) last[1] = max(last[1], sp[1])
            else out.add(longArrayOf(sp[0], sp[1]))
        }
        return out
    }

    private fun subtract(blocks: List<Span>, cuts: List<Span>): List<Span> {
        val out = ArrayList<Span>()
        for ((bs, be) in blocks.map { it[0] to it[1] }) {
            var cursor = bs
            for (c in cuts) {
                val cs = c[0]; val ce = c[1]
                if (ce <= cursor || cs >= be) continue
                if (cs > cursor) out.add(longArrayOf(cursor, cs))
                cursor = max(cursor, ce)
                if (cursor >= be) break
            }
            if (cursor < be) out.add(longArrayOf(cursor, be))
        }
        return out
    }

    private fun span(id: String, start: String, end: String, flags: MutableList<Flag>): Span? {
        val s = Zone.parseInstant(start)
        val e = Zone.parseInstant(end)
        if (s == null || e == null) { flags.add(Flag(id, "INVALID_TIME")); return null }
        if (e <= s) { flags.add(Flag(id, "END_NOT_AFTER_START")); return null }
        return longArrayOf(s, e)
    }

    private fun classify(records: List<SleepRecord>, flags: MutableList<Flag>): Map<String, Spans> {
        val bySource = LinkedHashMap<String, Spans>()
        fun of(source: String) = bySource.getOrPut(source) { Spans() }
        for (r in records) {
            when (r) {
                is SleepRecord.Ios -> {
                    if (r.value in IOS_IGNORED) continue
                    val asleep = r.value in IOS_ASLEEP
                    if (!asleep && r.value !in IOS_AWAKE) { flags.add(Flag(r.id, "UNKNOWN_VALUE")); continue }
                    val sp = span(r.id, r.start, r.end, flags) ?: continue
                    if (asleep) of(r.source).asleep.add(sp) else of(r.source).awake.add(sp)
                }
                is SleepRecord.AndroidSession -> {
                    val session = span(r.id, r.start, r.end, flags) ?: continue
                    if (r.stages.isEmpty()) { of(r.source).stageless.add(session); continue }
                    r.stages.forEachIndexed { i, st ->
                        val id = "${r.id}#$i"
                        if (st.stage in ANDROID_IGNORED) return@forEachIndexed
                        val asleep = st.stage in ANDROID_ASLEEP
                        if (!asleep && st.stage !in ANDROID_AWAKE) { flags.add(Flag(id, "UNKNOWN_VALUE")); return@forEachIndexed }
                        val sp = span(id, st.start, st.end, flags) ?: return@forEachIndexed
                        if (asleep) of(r.source).asleep.add(sp) else of(r.source).awake.add(sp)
                    }
                }
                is SleepRecord.Unknown -> flags.add(Flag(r.id, "UNKNOWN_PLATFORM"))
            }
        }
        return bySource
    }

    private fun chooseSource(bySource: Map<String, Spans>, selected: String?): SourceChoice {
        if (!selected.isNullOrEmpty()) return SourceChoice(selected, Selection.USER)
        // Thứ tự chuỗi theo đơn vị mã UTF-16, như so sánh < của JavaScript.
        val ordered = bySource.entries.sortedWith { a, b -> a.key.compareTo(b.key) }
        fun latest(pick: (Spans) -> List<Span>): String? {
            var best: String? = null
            var bestEnd = Long.MIN_VALUE
            var found = false
            for ((source, v) in ordered) for (sp in pick(v)) if (!found || sp[1] > bestEnd) { best = source; bestEnd = sp[1]; found = true }
            return best
        }
        val id = latest { it.asleep } ?: latest { it.stageless }
        return if (id != null) SourceChoice(id, Selection.MOST_RECENT_NEEDS_CONFIRMATION) else SourceChoice(null, Selection.NONE)
    }

    private fun episodes(blocks: List<Span>, zone: String): List<Episode> {
        val out = ArrayList<Episode>()
        var cur: Episode? = null
        for (b in blocks) {
            val s = b[0]; val e = b[1]
            val c = cur
            if (c != null && s - c.end <= EPISODE_GAP_MS) {
                c.end = e
                c.asleep += e - s
            } else {
                if (c != null) out.add(c)
                cur = Episode(s, e, e - s)
            }
        }
        cur?.let { out.add(it) }
        for (ep in out) {
            ep.date = Zone.localDate(ep.end, zone)
            if (ep.end - ep.start > MAX_EPISODE_MS) ep.error = "EPISODE_OVER_24H"
        }
        return out
    }

    private fun roundedMean(values: List<Long>): Long = floor(values.sum().toDouble() / values.size + 0.5).toLong()

    /** Tính chuỗi HealthDay cho 7 ngày đã kết thúc và hôm nay. Ném [IllegalArgumentException] khi zone, now hay revision sai. */
    fun computeHealthDays(input: SleepInput): HealthDays {
        val zone = input.analysisZone
        require(Zone.isValidZone(zone)) { "analysis_zone không hợp lệ" }
        val now = Zone.parseInstant(input.now) ?: throw IllegalArgumentException("now không hợp lệ")
        require(input.sourceRevision >= 0) { "source_revision không hợp lệ" }
        val flags = ArrayList<Flag>()
        val bySource = classify(input.records, flags)
        val source = chooseSource(bySource, input.selectedSource)
        val data = source.id?.let { bySource[it] } ?: Spans()
        val blocks = subtract(union(data.asleep), union(data.awake))
        val eps = episodes(blocks, zone)
        val stagelessDays = data.stageless.map { Zone.localDate(it[1], zone) }.toSet()

        val today = Zone.localDate(now, zone)
        val dates = (COMPLETED_DAYS downTo 1).map { Zone.addDays(today, -it.toLong()) } + today

        val steps = HashMap<String, Long?>()
        for (s in input.steps) {
            val ok = s.count != null && s.count >= 0 && !s.provenance.isNullOrEmpty()
            steps[s.localDate] = if (ok) s.count else null
        }

        val computedAt = Zone.iso(now)
        val episodeRows = ArrayList<EpisodeRow>()
        val rows = dates.map { date ->
            val onDay = eps.filter { it.date == date }
            var main: Episode? = null
            for (e in onDay) if (e.error == null) {
                val m = main
                if (m == null || e.asleep > m.asleep || (e.asleep == m.asleep && e.end > m.end)) main = e
            }
            for (e in onDay.sortedBy { it.end }) {
                episodeRows.add(
                    EpisodeRow(
                        date, if (e.error != null) EpisodeRole.ERROR else if (e === main) EpisodeRole.MAIN else EpisodeRole.SECONDARY,
                        Zone.iso(e.start), Zone.iso(e.end), e.asleep / 1000, e.error,
                    )
                )
            }
            val m = main
            val status = when {
                m != null -> SourceStatus.OBSERVED
                onDay.any { it.error != null } -> SourceStatus.DATA_ERROR
                date in stagelessDays -> SourceStatus.DURATION_UNKNOWN
                else -> SourceStatus.MISSING
            }
            HealthDay(
                localDate = date, zone = zone, sourceStatus = status, steps = steps[date],
                sleepSeconds = m?.let { it.asleep / 1000 }, coverageDays = 0, computedAt = computedAt,
                algorithmVersion = ALGORITHM_VERSION, sourceRevision = input.sourceRevision, complete = date != today,
            )
        }

        val completed = rows.filter { it.complete }
        val sleepObserved = completed.filter { it.sourceStatus == SourceStatus.OBSERVED }.map { it.sleepSeconds!! }
        val stepsObserved = completed.mapNotNull { it.steps }
        val days = rows.map { it.copy(coverageDays = sleepObserved.size) }

        return HealthDays(
            algorithmVersion = ALGORITHM_VERSION,
            analysisZone = zone,
            computedAt = computedAt,
            sourceRevision = input.sourceRevision,
            source = source,
            cacheKey = listOf(ALGORITHM_VERSION, zone, source.id ?: "-", input.sourceRevision.toString(), today).joinToString("|"),
            days = days,
            episodes = episodeRows,
            summary = HealthSummary(
                today = today,
                completedDays = COMPLETED_DAYS,
                sleepObservedDays = sleepObserved.size,
                sleepAverageSeconds = if (sleepObserved.size >= MIN_OBSERVED_DAYS) roundedMean(sleepObserved) else null,
                stepsObservedDays = stepsObserved.size,
                stepsAverage = if (stepsObserved.size >= MIN_OBSERVED_DAYS) roundedMean(stepsObserved) else null,
            ),
            flags = flags,
        )
    }

    /** Đọc đầu vào dạng JSON của fixture (cùng tên trường với sleep.js). */
    fun inputFromJson(j: Json): SleepInput = SleepInput(
        analysisZone = j["analysis_zone"]?.string ?: "",
        now = j["now"]?.string ?: "",
        selectedSource = j["selected_source"]?.string,
        sourceRevision = j["source_revision"]?.double?.let { if (it == floor(it)) it.toLong() else -1 } ?: -1,
        records = j["records"]?.array.orEmpty().map { r ->
            val id = r["id"]?.string ?: ""
            val source = r["source"]?.string ?: ""
            when {
                r["platform"]?.string == "ios" -> SleepRecord.Ios(id, source, r["value"]?.string ?: "", r["start"]?.string ?: "", r["end"]?.string ?: "")
                r["platform"]?.string == "android" && r["type"]?.string == "session" -> SleepRecord.AndroidSession(
                    id, source, r["start"]?.string ?: "", r["end"]?.string ?: "",
                    r["stages"]?.array.orEmpty().map { SleepRecord.Stage(it["stage"]?.string ?: "", it["start"]?.string ?: "", it["end"]?.string ?: "") },
                )
                else -> SleepRecord.Unknown(id, source)
            }
        },
        steps = j["steps"]?.array.orEmpty().map { s ->
            val c = s["count"]?.double
            StepsDay(s["local_date"]?.string ?: "", c?.takeIf { it == floor(it) }?.toLong(), s["provenance"]?.string)
        },
    )
}
