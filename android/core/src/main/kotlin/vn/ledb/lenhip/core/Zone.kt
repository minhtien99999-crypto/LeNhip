package vn.ledb.lenhip.core

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.math.floor

/**
 * Bản port của web/shared/zone.js. Thời điểm là mili giây UTC (Long); ngày local là chuỗi YYYY-MM-DD.
 * Múi đọc từ tzdb của Java (trên Android: tzdata của hệ thống), không phải ICU của trình duyệt.
 */
object Zone {
    private val ZONE_CHARS = Regex("^[A-Za-z0-9_+\\-/]+$")
    private val available: Set<String> by lazy { ZoneId.getAvailableZoneIds() }

    /** Chỉ nhận tên IANA (không nhận độ lệch như "+07"), giống bộ lọc của zone.js. */
    fun isValidZone(zone: String?): Boolean =
        zone != null && zone.length in 1..64 && ZONE_CHARS.matches(zone) && (zone in available || zone == "UTC")

    fun localDate(ms: Long, zone: String): String =
        formatDate(Instant.ofEpochMilli(ms).atZone(ZoneId.of(zone)).toLocalDate())

    fun addDays(date: String, n: Long): String = formatDate(parseDate(date).plusDays(n))

    fun parseDate(date: String): LocalDate {
        val m = DATE.matchEntire(date) ?: throw IllegalArgumentException("Ngày không hợp lệ")
        return LocalDate.of(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt())
    }

    private fun formatDate(d: LocalDate): String =
        String.format(java.util.Locale.ROOT, "%04d-%02d-%02d", d.year, d.monthValue, d.dayOfMonth)

    /**
     * RFC 3339 có múi (Z hoặc ±hh:mm) sang mili giây UTC; null khi sai (zone.js trả NaN).
     * Giữ đúng hành vi của zone.js, kể cả: phần lẻ giây lấy floor(Number(frac) × 1000); năm 0000–0099 bị Date.UTC hiểu là 1900–1999.
     */
    fun parseInstant(s: String?): Long? {
        if (s == null) return null
        val m = INSTANT.matchEntire(s) ?: return null
        val g = m.groupValues
        var y = g[1].toInt()
        val mo = g[2].toInt(); val d = g[3].toInt(); val h = g[4].toInt(); val mi = g[5].toInt(); val se = g[6].toInt()
        if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || se > 59) return null
        if (y in 0..99) y += 1900
        if (d > LocalDate.of(y, mo, 1).lengthOfMonth()) return null
        var ms = LocalDate.of(y, mo, d).toEpochDay() * 86_400_000L + (h * 3600L + mi * 60L + se) * 1000L
        val frac = g[7]
        if (frac.isNotEmpty()) ms += floor(("0$frac").toDouble() * 1000).toLong()
        val tz = g[8]
        if (tz != "Z") {
            val sign = if (tz[0] == '-') -1 else 1
            val oh = tz.substring(1, 3).toInt(); val om = tz.substring(4, 6).toInt()
            if (oh > 23 || om > 59) return null
            ms -= sign * (oh * 60L + om) * 60_000L
        }
        return ms
    }

    /** Như Date.prototype.toISOString: YYYY-MM-DDTHH:mm:ss.sssZ. */
    fun iso(ms: Long): String {
        val t = Instant.ofEpochMilli(ms).atOffset(ZoneOffset.UTC)
        return String.format(java.util.Locale.ROOT, "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
            t.year, t.monthValue, t.dayOfMonth, t.hour, t.minute, t.second, t.nano / 1_000_000,
        )
    }

    private val DATE = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")
    private val INSTANT = Regex("^(\\d{4})-(\\d{2})-(\\d{2})T(\\d{2}):(\\d{2}):(\\d{2})(\\.\\d{1,9})?(Z|[+-]\\d{2}:\\d{2})$")
}
