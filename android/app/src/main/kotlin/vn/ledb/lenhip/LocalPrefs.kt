package vn.ledb.lenhip

import android.content.Context
import java.time.ZoneId
import vn.ledb.lenhip.core.Json
import vn.ledb.lenhip.core.Zone

/**
 * Dữ liệu riêng của app trên máy: lựa chọn bật từng mục, nguồn ngủ đã xác nhận, analysis_zone, số revision và dấu vân tay (băm).
 * Không có số liệu sức khỏe. Không sao lưu (xem data_extraction_rules.xml).
 */
class LocalPrefs(context: Context) {
    private val p = context.getSharedPreferences("lenhip_local", Context.MODE_PRIVATE)

    var sleepEnabled: Boolean
        get() = p.getBoolean("sleep_enabled", false)
        set(v) = p.edit().putBoolean("sleep_enabled", v).apply()
    var stepsEnabled: Boolean
        get() = p.getBoolean("steps_enabled", false)
        set(v) = p.edit().putBoolean("steps_enabled", v).apply()
    var selectedSource: String?
        get() = p.getString("selected_source", null)
        set(v) = p.edit().putString("selected_source", v).apply()
    var revision: Long
        get() = p.getLong("source_revision", 0)
        set(v) = p.edit().putLong("source_revision", v).apply()
    var fingerprint: String?
        get() = p.getString("fingerprint", null)
        set(v) = p.edit().putString("fingerprint", v).apply()

    /** analysis_zone cố định từ lần mở đầu (SRS V1.1 §07); đổi zone là thao tác riêng, tính lại cả chuỗi. */
    val analysisZone: String
        get() = p.getString("analysis_zone", null)?.takeIf { Zone.isValidZone(it) } ?: ZoneId.systemDefault().id.also {
            p.edit().putString("analysis_zone", it).apply()
        }

    fun export(): Json = Json.obj(
        "scope" to Json.of("app_local_only"),
        "sleep_enabled" to Json.of(sleepEnabled),
        "steps_enabled" to Json.of(stepsEnabled),
        "selected_source" to Json.of(selectedSource),
        "analysis_zone" to Json.of(analysisZone),
        "source_revision" to Json.of(revision),
    )

    fun erase() = p.edit().clear().apply()
}
