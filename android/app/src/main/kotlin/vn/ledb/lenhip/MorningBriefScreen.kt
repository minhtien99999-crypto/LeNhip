package vn.ledb.lenhip

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.text.NumberFormat
import java.time.format.DateTimeFormatter
import java.util.Locale
import vn.ledb.lenhip.core.Availability
import vn.ledb.lenhip.core.Brief
import vn.ledb.lenhip.core.BriefLine
import vn.ledb.lenhip.core.HealthType
import vn.ledb.lenhip.core.LineState
import vn.ledb.lenhip.core.Zone

private val VI = Locale.forLanguageTag("vi-VN")

/**
 * Bản tóm tắt buổi sáng (G1‑H): giấc ngủ đêm qua và bước chân hôm qua, mỗi dòng nói rõ có dữ liệu, thiếu dữ liệu, nguồn chưa
 * sẵn sàng, quyền đang tắt hay chưa bật. Thiếu dữ liệu không bao giờ hiện thành 0. Không điểm sức khỏe, không suy luận bệnh.
 * Bố cục theo PA06: một thẻ, mỗi dòng có biểu tượng, chữ đậm và chữ phụ; nút chính màu cyan cao ≥ 48 dp.
 */
@Composable
fun MorningBriefScreen(
    state: BriefUiState,
    onEnable: (HealthType) -> Unit,
    onOpenSettings: () -> Unit,
    onUpdate: () -> Unit,
    onConfirmSource: (String) -> Unit,
    onRefresh: () -> Unit,
) {
    Column(
        Modifier.fillMaxSize().background(Pa06.bg).safeDrawingPadding().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text(stringResource(R.string.brand), color = Pa06.text, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
        HorizontalDivider(color = Pa06.border)
        Text(stringResource(R.string.brief_title), color = Pa06.text, style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold,
            modifier = Modifier.semantics { heading() })
        state.health?.today?.let { today ->
            val label = Zone.parseDate(today).format(DateTimeFormatter.ofPattern("EEEE, d/M/yyyy", VI))
            Text(stringResource(R.string.brief_date, label, state.zone), color = Pa06.muted, style = MaterialTheme.typography.bodyMedium)
        }

        if (state.loading && state.health == null) {
            Text(stringResource(R.string.brief_loading), color = Pa06.muted)
            return@Column
        }
        val health = state.health ?: return@Column

        Surface(color = Pa06.card, shape = RoundedCornerShape(16.dp), border = BorderStroke(1.dp, Pa06.border)) {
            Column(Modifier.padding(16.dp)) {
                SleepRow(health.sleep, onEnable, onOpenSettings)
                HorizontalDivider(color = Pa06.border, modifier = Modifier.padding(vertical = 12.dp))
                StepsRow(health.steps, onEnable, onOpenSettings)
            }
        }

        when (state.availability) {
            Availability.UPDATE_REQUIRED -> {
                Text(stringResource(R.string.availability_update_required), color = Pa06.muted)
                OutlinedButton(onClick = onUpdate, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.availability_update_button)) }
            }
            Availability.PROFILE_UNSUPPORTED -> Text(stringResource(R.string.availability_profile_unsupported), color = Pa06.muted)
            Availability.OS_UNSUPPORTED -> Text(stringResource(R.string.availability_os_unsupported), color = Pa06.muted)
            else -> {}
        }

        val source = state.sourceId
        if (health.sourceNeedsConfirmation && source != null) {
            Text(stringResource(R.string.brief_source_confirm, source), color = Pa06.muted, style = MaterialTheme.typography.bodyMedium)
            OutlinedButton(onClick = { onConfirmSource(source) }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                Text(stringResource(R.string.brief_source_confirm_button))
            }
        }

        if (health.sleep.state == LineState.MISSING || health.steps.state == LineState.MISSING) {
            Text(stringResource(R.string.brief_missing_help), color = Pa06.muted, style = MaterialTheme.typography.bodyMedium)
        }

        Spacer(Modifier.height(8.dp))
        OutlinedButton(onClick = onRefresh, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.brief_refresh)) }
        Text(stringResource(R.string.brief_local_note), color = Pa06.muted, style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
private fun SleepRow(line: BriefLine, onEnable: (HealthType) -> Unit, onOpenSettings: () -> Unit) {
    val text = when (line.state) {
        LineState.DATA -> stringResource(R.string.brief_sleep, duration(line.value!!))
        LineState.MISSING -> stringResource(R.string.brief_sleep_missing)
        LineState.UNAVAILABLE -> stringResource(R.string.brief_unavailable)
        LineState.REVOKED -> stringResource(R.string.brief_sleep_revoked)
        LineState.OFF -> stringResource(R.string.brief_sleep_off)
    }
    BriefRow("☾", stringResource(R.string.brief_sleep_label), text, line.state, { onEnable(HealthType.SLEEP) }, stringResource(R.string.brief_sleep_enable), onOpenSettings)
}

@Composable
private fun StepsRow(line: BriefLine, onEnable: (HealthType) -> Unit, onOpenSettings: () -> Unit) {
    val text = when (line.state) {
        LineState.DATA -> stringResource(R.string.brief_steps, NumberFormat.getIntegerInstance(VI).format(line.value!!))
        LineState.MISSING -> stringResource(R.string.brief_steps_missing)
        LineState.UNAVAILABLE -> stringResource(R.string.brief_unavailable)
        LineState.REVOKED -> stringResource(R.string.brief_steps_revoked)
        LineState.OFF -> stringResource(R.string.brief_steps_off)
    }
    BriefRow("⋰", stringResource(R.string.brief_steps_label), text, line.state, { onEnable(HealthType.STEPS) }, stringResource(R.string.brief_steps_enable), onOpenSettings)
}

@Composable
private fun duration(seconds: Long): String {
    val (h, m) = Brief.hoursMinutes(seconds)
    return when {
        h == 0L -> stringResource(R.string.duration_m, m.toInt())
        m == 0L -> stringResource(R.string.duration_h, h.toInt())
        else -> stringResource(R.string.duration_hm, h.toInt(), m.toInt())
    }
}

@Composable
private fun BriefRow(
    glyph: String, label: String, text: String, state: LineState,
    onEnable: () -> Unit, enableLabel: String, onOpenSettings: () -> Unit,
) {
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        // Trạng thái luôn có chữ, biểu tượng chỉ trang trí (V3.0.0 §3: «trạng thái chữ + biểu tượng»).
        Box(Modifier.size(28.dp).background(Pa06.bg, CircleShape).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
            Text(glyph, color = Pa06.cta)
        }
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(label, color = Pa06.muted, style = MaterialTheme.typography.labelLarge)
            Text(
                text,
                color = if (state == LineState.DATA) Pa06.text else Pa06.muted,
                style = if (state == LineState.DATA) MaterialTheme.typography.titleLarge else MaterialTheme.typography.bodyLarge,
                fontWeight = if (state == LineState.DATA) FontWeight.Bold else FontWeight.Normal,
            )
            when (state) {
                LineState.OFF -> Button(onClick = onEnable, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(enableLabel) }
                LineState.REVOKED -> OutlinedButton(onClick = onOpenSettings, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                    Text(stringResource(R.string.brief_open_settings))
                }
                else -> {}
            }
        }
    }
}
