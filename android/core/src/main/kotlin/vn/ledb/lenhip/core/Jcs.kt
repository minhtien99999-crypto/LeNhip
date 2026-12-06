package vn.ledb.lenhip.core

import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import java.security.MessageDigest
import java.util.Base64

/**
 * RFC 8785 (JCS), bản port của web/shared/jcs.js; chạy cùng contracts/fixtures/jcs-vectors.json.
 * Khóa xếp theo đơn vị mã UTF-16 (String.compareTo của Kotlin), số in như Number.prototype.toString của ECMAScript,
 * chuỗi thoát như JSON.stringify. Từ chối số không hữu hạn và chuỗi có surrogate lẻ.
 */
object Jcs {
    private const val MAX_DEPTH = 64

    fun canonicalize(value: Json): String = StringBuilder().also { write(value, 0, it) }.toString()

    /** SHA-256 trên byte UTF-8 của dạng JCS, base64url không padding. */
    fun digest(value: Json): String =
        Base64.getUrlEncoder().withoutPadding().encodeToString(
            MessageDigest.getInstance("SHA-256").digest(canonicalize(value).toByteArray(Charsets.UTF_8)),
        )

    private fun write(v: Json, depth: Int, out: StringBuilder) {
        require(depth <= MAX_DEPTH) { "JCS: lồng quá sâu" }
        when (v) {
            Json.Null -> out.append("null")
            is Json.Bool -> out.append(if (v.value) "true" else "false")
            is Json.Num -> out.append(number(v.value))
            is Json.Str -> string(v.value, out)
            is Json.Arr -> {
                out.append('[')
                v.items.forEachIndexed { i, x -> if (i > 0) out.append(','); write(x, depth + 1, out) }
                out.append(']')
            }
            is Json.Obj -> {
                out.append('{')
                v.fields.keys.sorted().forEachIndexed { i, k ->
                    if (i > 0) out.append(',')
                    string(k, out)
                    out.append(':')
                    write(v.fields.getValue(k), depth + 1, out)
                }
                out.append('}')
            }
        }
    }

    fun isWellFormed(s: String): Boolean {
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (c.isHighSurrogate()) {
                if (i + 1 >= s.length || !s[i + 1].isLowSurrogate()) return false
                i += 2
                continue
            }
            if (c.isLowSurrogate()) return false
            i++
        }
        return true
    }

    private fun string(s: String, out: StringBuilder) {
        require(isWellFormed(s)) { "JCS: chuỗi có surrogate lẻ" }
        out.append('"')
        for (c in s) {
            when (c) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '\b' -> out.append("\\b")
                '\u000c' -> out.append("\\f")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                else -> if (c < ' ') out.append("\\u").append(String.format(java.util.Locale.ROOT, "%04x", c.code)) else out.append(c)
            }
        }
        out.append('"')
    }

    /**
     * Number::toString của ECMAScript (ECMA-262 §6.1.6.1.20). Chữ số là dạng thập phân ngắn nhất đọc lại đúng giá trị: thử độ chính
     * xác 1..17 với BigDecimal, lấy số gần nhất ở độ dài đầu tiên đọc lại được. Không dựa vào Double.toString vì bản Android khác JDK.
     */
    fun number(d: Double): String {
        require(d.isFinite()) { "JCS: số phải hữu hạn" }
        if (d == 0.0) return "0" // gồm cả -0
        if (d < 0) return "-" + number(-d)
        val exact = BigDecimal(d)
        var bd = exact
        for (p in 1..17) {
            val r = exact.round(MathContext(p, RoundingMode.HALF_EVEN))
            if (r.toDouble() == d) { bd = r; break }
        }
        bd = bd.stripTrailingZeros()
        val s = bd.unscaledValue().toString()
        val k = s.length
        val n = k - bd.scale() // giá trị = 0.s × 10^n
        return when {
            n in k..21 -> s + "0".repeat(n - k)
            n in 1..21 -> s.substring(0, n) + "." + s.substring(n)
            n in -5..0 -> "0." + "0".repeat(-n) + s
            else -> {
                val e = n - 1
                val exp = (if (e >= 0) "+" else "-") + kotlin.math.abs(e)
                if (k == 1) s + "e" + exp else s[0] + "." + s.substring(1) + "e" + exp
            }
        }
    }
}
