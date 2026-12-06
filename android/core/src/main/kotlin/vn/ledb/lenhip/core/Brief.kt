package vn.ledb.lenhip.core

/*
 * Phần sức khỏe của Bản tóm tắt buổi sáng (SRS V2.0 §01 G1‑H, §03), thuần và dùng chung cho mọi màn hình Android.
 * Tương ứng web/shared/brief-health.js, nhưng tách riêng giấc ngủ và bước chân vì §03 yêu cầu xin quyền từng mục khi người dùng bật
 * mục đó. Mỗi dòng phân biệt: có dữ liệu, thiếu dữ liệu, nguồn không sẵn sàng, quyền bị thu hồi, và chưa bật.
 * Khi hệ điều hành không cho phân biệt từ chối với không có dữ liệu (HealthKit), dòng hiện «thiếu dữ liệu» trung tính.
 */

/** Kết quả availability() của HealthSource (SRS V1.1 §06). */
enum class Availability { AVAILABLE, OS_UNSUPPORTED, PROFILE_UNSUPPORTED, UPDATE_REQUIRED, UNKNOWN }

/** Loại dữ liệu xin đọc. Beta chỉ có hai loại này. */
enum class HealthType { STEPS, SLEEP }

/**
 * Lựa chọn của người dùng trong app cộng quyền của hệ điều hành cho một mục.
 * - NOT_ENABLED: người dùng chưa bật mục này trong LeNhip, chưa xin quyền.
 * - ENABLED: đã bật; quyền OS đã cấp hoặc OS không cho biết (iOS).
 * - REVOKED: đã bật nhưng OS báo quyền đã bị thu hồi (chỉ Android biết chắc), hoặc người dùng tắt lại trong LeNhip.
 */
enum class Access { NOT_ENABLED, ENABLED, REVOKED }

enum class LineState { DATA, MISSING, UNAVAILABLE, REVOKED, OFF }

data class BriefLine(val state: LineState, val value: Long?)

data class MorningBriefHealth(
    /** Giấc ngủ đêm qua = episode chính kết thúc trong ngày hôm nay (local). Đơn vị giây. */
    val sleep: BriefLine,
    /** Bước chân của ngày hôm qua (ngày đã kết thúc gần nhất). */
    val steps: BriefLine,
    /** Ngày hôm nay theo analysis_zone, để giao diện ghi rõ ngày của số liệu. */
    val today: String?,
    /** Nguồn ngủ tự chọn, cần người dùng xác nhận (LNH-SLEEP-1 bước 1). */
    val sourceNeedsConfirmation: Boolean,
)

object Brief {
    fun health(availability: Availability, sleepAccess: Access, stepsAccess: Access, days: HealthDays?): MorningBriefHealth {
        val list = days?.days.orEmpty()
        val today = list.lastOrNull()
        val yesterday = if (list.size >= 2) list[list.size - 2] else null
        fun line(access: Access, value: Long?): BriefLine = when {
            access == Access.NOT_ENABLED -> BriefLine(LineState.OFF, null)
            access == Access.REVOKED -> BriefLine(LineState.REVOKED, null)
            availability != Availability.AVAILABLE || days == null || list.size < 2 -> BriefLine(LineState.UNAVAILABLE, null)
            value == null -> BriefLine(LineState.MISSING, null)
            else -> BriefLine(LineState.DATA, value)
        }
        return MorningBriefHealth(
            sleep = line(sleepAccess, today?.sleepSeconds),
            steps = line(stepsAccess, yesterday?.steps),
            today = days?.summary?.today,
            sourceNeedsConfirmation = sleepAccess == Access.ENABLED && days?.source?.selection == Selection.MOST_RECENT_NEEDS_CONFIRMATION,
        )
    }

    /** Giờ và phút của một thời lượng, làm tròn xuống phút như formatDuration() của web. */
    fun hoursMinutes(seconds: Long): Pair<Long, Long> {
        val m = seconds / 60
        return (m / 60) to (m % 60)
    }
}
