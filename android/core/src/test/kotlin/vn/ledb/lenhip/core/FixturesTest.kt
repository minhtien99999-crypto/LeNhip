package vn.ledb.lenhip.core

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlin.test.fail

/** LNH-D02 (phần chạy được trên JVM): fixture LNH-SLEEP-1 S01–S16 và vector JCS dùng chung với web và iOS (T03, T14). */
class FixturesTest {
    private val contracts = File(System.getProperty("lenhip.contracts") ?: "../../contracts")

    private fun read(f: File) = Json.parse(f.readText(Charsets.UTF_8))

    @Test
    fun sleepFixtures() {
        val files = File(contracts, "fixtures/sleep").listFiles { f -> f.name.endsWith(".json") }!!.sortedBy { it.name }
        assertEquals((1..16).map { "S%02d.json".format(it) }, files.map { it.name })
        var cases = 0
        for (f in files) {
            val doc = read(f)
            assertEquals(ALGORITHM_VERSION, doc["algorithm_version"]?.string, f.name)
            for ((i, c) in doc["cases"]!!.array!!.withIndex()) {
                val out = Sleep.computeHealthDays(Sleep.inputFromJson(c["input"]!!)).toJson()
                val expected = c["expected"]!!
                if (!out.sameAs(expected)) fail("${f.name} ca $i khác fixture:\n  có:   ${Jcs.canonicalize(out)}\n  cần: ${Jcs.canonicalize(expected)}")
                cases++
            }
        }
        assertTrue(cases >= 16)
    }

    @Test
    fun jcsVectors() {
        val doc = read(File(contracts, "fixtures/jcs-vectors.json"))
        for (v in doc["vectors"]!!.array!!) {
            val name = v["name"]!!.string
            val input = Json.parse(v["input_json"]!!.string!!)
            assertEquals(v["canonical"]!!.string, Jcs.canonicalize(input), "$name: dạng chuẩn")
            assertEquals(v["sha256_b64url"]!!.string, Jcs.digest(input), "$name: digest")
        }
    }

    @Test
    fun jcsNumbers() {
        val cases = mapOf(
            0.1 to "0.1", 1e21 to "1e+21", 1e20 to "100000000000000000000", 1.5e-7 to "1.5e-7", 123.456 to "123.456",
            -0.0 to "0", 5e-324 to "5e-324", Double.MAX_VALUE to "1.7976931348623157e+308", 0.3 - 0.1 to "0.19999999999999998",
        )
        for ((d, s) in cases) assertEquals(s, Jcs.number(d), "số $d")
        assertFailsWith<IllegalArgumentException> { Jcs.number(Double.NaN) }
        assertFailsWith<IllegalArgumentException> { Jcs.canonicalize(Json.Str("\uD800")) }
    }

    @Test
    fun rejectsBadInput() {
        val ok = SleepInput("Asia/Ho_Chi_Minh", "2026-11-11T03:00:00Z", null, 0, emptyList())
        Sleep.computeHealthDays(ok)
        assertFailsWith<IllegalArgumentException> { Sleep.computeHealthDays(ok.copy(analysisZone = "Mars/Base")) }
        assertFailsWith<IllegalArgumentException> { Sleep.computeHealthDays(ok.copy(analysisZone = "../etc")) }
        assertFailsWith<IllegalArgumentException> { Sleep.computeHealthDays(ok.copy(now = "2026-11-11 03:00")) }
        assertFailsWith<IllegalArgumentException> { Sleep.computeHealthDays(ok.copy(sourceRevision = -1)) }
    }
}
