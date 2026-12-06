package vn.ledb.lenhip.core

/**
 * Giá trị JSON tối thiểu, không thư viện ngoài. Dùng cho JCS (RFC 8785), đọc fixture và tệp xuất cục bộ.
 * Số luôn là Double như ECMAScript, để JCS in số giống hệt JSON.stringify.
 */
sealed class Json {
    object Null : Json()
    data class Bool(val value: Boolean) : Json()
    data class Num(val value: Double) : Json()
    data class Str(val value: String) : Json()
    data class Arr(val items: List<Json>) : Json()
    /** Giữ thứ tự chèn; JCS tự xếp lại khóa. */
    data class Obj(val fields: Map<String, Json>) : Json()

    operator fun get(key: String): Json? = (this as? Obj)?.fields?.get(key)
    val string: String? get() = (this as? Str)?.value
    val double: Double? get() = (this as? Num)?.value
    val array: List<Json>? get() = (this as? Arr)?.items
    val isNull: Boolean get() = this === Null

    companion object {
        fun of(v: String?): Json = if (v == null) Null else Str(v)
        fun of(v: Long?): Json = if (v == null) Null else Num(v.toDouble())
        fun of(v: Int?): Json = if (v == null) Null else Num(v.toDouble())
        fun of(v: Boolean): Json = Bool(v)
        fun obj(vararg pairs: Pair<String, Json>): Json = Obj(linkedMapOf(*pairs))

        /** Phân tích JSON chặt (RFC 8259). Ném [IllegalArgumentException] khi sai cú pháp. */
        fun parse(text: String): Json {
            val p = Parser(text)
            p.ws()
            val v = p.value(0)
            p.ws()
            require(p.i == text.length) { "JSON: thừa ký tự ở vị trí ${p.i}" }
            return v
        }
    }

    /** So sánh theo nghĩa JSON: đối tượng không phụ thuộc thứ tự khóa, số so như Double. */
    fun sameAs(other: Json): Boolean = when {
        this is Obj && other is Obj -> fields.keys == other.fields.keys && fields.all { (k, v) -> v.sameAs(other.fields.getValue(k)) }
        this is Arr && other is Arr -> items.size == other.items.size && items.indices.all { items[it].sameAs(other.items[it]) }
        else -> this == other
    }

    private class Parser(val s: String) {
        var i = 0

        fun ws() {
            while (i < s.length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r')) i++
        }

        fun value(depth: Int): Json {
            require(depth <= 256) { "JSON: lồng quá sâu" }
            require(i < s.length) { "JSON: hết dữ liệu" }
            return when (s[i]) {
                '{' -> obj(depth)
                '[' -> arr(depth)
                '"' -> Str(str())
                't' -> lit("true", Bool(true))
                'f' -> lit("false", Bool(false))
                'n' -> lit("null", Null)
                else -> num()
            }
        }

        fun lit(word: String, v: Json): Json {
            require(s.startsWith(word, i)) { "JSON: ký tự lạ ở vị trí $i" }
            i += word.length
            return v
        }

        fun obj(depth: Int): Json {
            i++
            val out = LinkedHashMap<String, Json>()
            ws()
            if (i < s.length && s[i] == '}') { i++; return Obj(out) }
            while (true) {
                ws()
                require(i < s.length && s[i] == '"') { "JSON: cần khóa ở vị trí $i" }
                val k = str()
                ws()
                require(i < s.length && s[i] == ':') { "JSON: cần ':' ở vị trí $i" }
                i++
                ws()
                require(!out.containsKey(k)) { "JSON: khóa trùng $k" }
                out[k] = value(depth + 1)
                ws()
                require(i < s.length) { "JSON: hết dữ liệu" }
                if (s[i] == ',') { i++; continue }
                require(s[i] == '}') { "JSON: cần '}' ở vị trí $i" }
                i++
                return Obj(out)
            }
        }

        fun arr(depth: Int): Json {
            i++
            val out = ArrayList<Json>()
            ws()
            if (i < s.length && s[i] == ']') { i++; return Arr(out) }
            while (true) {
                ws()
                out.add(value(depth + 1))
                ws()
                require(i < s.length) { "JSON: hết dữ liệu" }
                if (s[i] == ',') { i++; continue }
                require(s[i] == ']') { "JSON: cần ']' ở vị trí $i" }
                i++
                return Arr(out)
            }
        }

        fun str(): String {
            i++
            val sb = StringBuilder()
            while (true) {
                require(i < s.length) { "JSON: chuỗi chưa đóng" }
                val c = s[i++]
                when {
                    c == '"' -> return sb.toString()
                    c == '\\' -> {
                        require(i < s.length) { "JSON: chuỗi chưa đóng" }
                        when (val e = s[i++]) {
                            '"' -> sb.append('"'); '\\' -> sb.append('\\'); '/' -> sb.append('/')
                            'b' -> sb.append('\b'); 'f' -> sb.append('\u000c'); 'n' -> sb.append('\n')
                            'r' -> sb.append('\r'); 't' -> sb.append('\t')
                            'u' -> {
                                require(i + 4 <= s.length) { "JSON: \\u thiếu chữ số" }
                                sb.append(s.substring(i, i + 4).toInt(16).toChar())
                                i += 4
                            }
                            else -> throw IllegalArgumentException("JSON: thoát lạ \\$e")
                        }
                    }
                    c < ' ' -> throw IllegalArgumentException("JSON: ký tự điều khiển trong chuỗi")
                    else -> sb.append(c)
                }
            }
        }

        fun num(): Json {
            val m = NUMBER.matchAt(s, i) ?: throw IllegalArgumentException("JSON: số sai ở vị trí $i")
            i += m.value.length
            return Num(m.value.toDouble())
        }
    }
}

private val NUMBER = Regex("-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?")
