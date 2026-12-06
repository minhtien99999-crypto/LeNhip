package vn.ledb.lenhip

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import vn.ledb.lenhip.core.Access
import vn.ledb.lenhip.core.Availability
import vn.ledb.lenhip.core.Brief
import vn.ledb.lenhip.core.HealthDays
import vn.ledb.lenhip.core.HealthType
import vn.ledb.lenhip.core.MorningBriefHealth
import vn.ledb.lenhip.core.Sleep

data class BriefUiState(
    val loading: Boolean = true,
    val availability: Availability = Availability.UNKNOWN,
    val zone: String = "",
    val health: MorningBriefHealth? = null,
    val sourceId: String? = null,
)

/**
 * Dựng Bản tóm tắt buổi sáng hoàn toàn trên thiết bị (SRS V2.0 §03, X11): không gọi mạng, không gọi LeLe.
 * Số liệu chỉ ở trong bộ nhớ của tiến trình; tắt app là hết.
 */
class BriefViewModel(app: Application) : AndroidViewModel(app) {
    val prefs = LocalPrefs(app)
    private val source = HealthConnectSource(app, prefs)
    private val _state = MutableStateFlow(BriefUiState())
    val state: StateFlow<BriefUiState> = _state

    fun access(type: HealthType, granted: Set<HealthType>): Access {
        val enabled = if (type == HealthType.SLEEP) prefs.sleepEnabled else prefs.stepsEnabled
        return when {
            !enabled -> Access.NOT_ENABLED
            type in granted -> Access.ENABLED
            else -> Access.REVOKED
        }
    }

    fun reload() = viewModelScope.launch {
        _state.value = _state.value.copy(loading = true)
        val zone = prefs.analysisZone
        val availability = runCatching { source.availability() }.getOrDefault(Availability.UNKNOWN)
        var granted = emptySet<HealthType>()
        var days: HealthDays? = null
        if (availability == Availability.AVAILABLE) {
            granted = runCatching { source.grantedTypes() }.getOrDefault(emptySet())
            val types = granted.filter { access(it, granted) == Access.ENABLED }.toSet()
            if (types.isNotEmpty()) {
                days = runCatching { Sleep.computeHealthDays(source.readWindow(zone, System.currentTimeMillis(), types)) }.getOrNull()
            }
        }
        val health = Brief.health(availability, access(HealthType.SLEEP, granted), access(HealthType.STEPS, granted), days)
        _state.value = BriefUiState(false, availability, zone, health, days?.source?.id)
    }

    /** Người dùng bật một mục: ghi lựa chọn trước, rồi Activity xin đúng một quyền ở foreground. */
    fun enable(type: HealthType) {
        if (type == HealthType.SLEEP) prefs.sleepEnabled = true else prefs.stepsEnabled = true
    }

    fun confirmSource(id: String) {
        prefs.selectedSource = id
        reload()
    }
}
