package vn.ledb.lenhip.core

/**
 * Hợp đồng HealthSource v1 (SRS V1.1 §06, V2.0 §03), phần không phụ thuộc hệ điều hành. Adapter Health Connect nằm ở module app.
 *
 * - availability(): AVAILABLE, OS_UNSUPPORTED, PROFILE_UNSUPPORTED, UPDATE_REQUIRED hoặc UNKNOWN.
 * - requestReadAccess(types): chạy ở foreground, từng loại riêng. Kết quả chỉ nói yêu cầu đã hoàn tất, không suy ra đã được cấp.
 * - readWindow(): đọc thô cửa sổ 8 ngày local (7 ngày đã kết thúc và hôm nay) sang [SleepInput]; phép tính dùng chung
 *   [Sleep.computeHealthDays]. Dữ liệu không rời thiết bị, không gửi máy chủ.
 * - refreshAndInvalidate(): khi đổi nguồn, quyền, mẫu sửa/xóa hoặc zone: đọc lại cả cửa sổ, tăng source_revision nếu dữ liệu đổi.
 * - exportLocalData() / eraseCache(): chỉ dữ liệu riêng của app (lựa chọn, dấu vân tay revision), không phải dữ liệu của OS.
 */
interface HealthSource {
    suspend fun availability(): Availability
    suspend fun grantedTypes(): Set<HealthType>?
    suspend fun readWindow(analysisZone: String, nowMs: Long, types: Set<HealthType>): SleepInput
    suspend fun refreshAndInvalidate()
    fun exportLocalData(): Json
    fun eraseCache()
}

/**
 * Tính source_revision từ dấu vân tay của bản ghi đã đọc: đổi bản ghi (thêm, sửa, xóa) hay đổi nguồn chọn thì revision tăng một.
 * Lưu trữ chỉ giữ số revision và một chuỗi băm, không giữ số liệu.
 */
class RevisionCounter(private var revision: Long = 0, private var fingerprint: String? = null) {
    fun next(records: List<SleepRecord>, steps: List<StepsDay>, selectedSource: String?): Long {
        val fp = fingerprintOf(records, steps, selectedSource)
        if (fingerprint != null && fp != fingerprint) revision++
        fingerprint = fp
        return revision
    }

    fun state(): Pair<Long, String?> = revision to fingerprint

    companion object {
        fun fingerprintOf(records: List<SleepRecord>, steps: List<StepsDay>, selectedSource: String?): String {
            val parts = records.map { it.toString() }.sorted() + steps.map { it.toString() }.sorted() + listOf(selectedSource ?: "-")
            return Jcs.digest(Json.Arr(parts.map { Json.Str(it) }))
        }
    }
}
