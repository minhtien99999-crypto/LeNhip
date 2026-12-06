package vn.ledb.lenhip

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

/** Bảng màu PA06 Cyan Đêm (đặc tả V3.0.0 §3, tài liệu tham khảo): nền, thẻ, viền, CTA, chữ, chữ phụ; LeLe hổ phách. */
object Pa06 {
    val bg = Color(0xFF0A202B)
    val card = Color(0xFF112F3C)
    val border = Color(0xFF2B505E)
    val cta = Color(0xFF68E7EB)
    val text = Color(0xFFEDF8FA)
    val muted = Color(0xFFB4CBD3)
    val amber = Color(0xFFF2B35B) // giả định: mã hổ phách lấy gần đúng từ ảnh mẫu, chưa có mã gốc
}

@Composable
fun LeNhipTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Pa06.cta, onPrimary = Pa06.bg, background = Pa06.bg, onBackground = Pa06.text,
            surface = Pa06.card, onSurface = Pa06.text, onSurfaceVariant = Pa06.muted, outline = Pa06.border,
        ),
        content = content,
    )
}
