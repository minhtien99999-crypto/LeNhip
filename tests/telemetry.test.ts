// Telemetry beta opt-in và đo cohort D7/D28 (SRS V1.1 mục 24–26, SRS V2.0 mục 13; LNH-D08, LNH-D12; LNH-T70, LNH-T71; ca T16) qua
// API thật: ma trận cổng, allowlist thuộc tính, chống trùng, khoảng thời gian, hạn mức; ghi danh cohort; định nghĩa LNH-KPI-1 ở các
// mốc biên (72 giờ, Ngày 1 theo analysis_zone, đủ ngày); báo cáo có mẫu số, thiếu telemetry, ẩn nhóm nhỏ; rút đồng ý, xóa, xuất,
// restore rồi nạp lại sổ thu hồi; dọn sau 120 ngày. Mọi người dùng ở đây là tài khoản tổng hợp.
import { test } from "node:test";
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { join } from "node:path";
import { DAY, HOUR } from "../src/core/clock.ts";
import { MESSAGES } from "../src/core/errors.ts";
import { MODULES } from "../src/server/modules.ts";
import { applyRevocations, backupLedger, restoreLedgerFile } from "../src/server/recovery.ts";
import { DEMO_WS, grantConsentsDirect } from "../src/server/seed.ts";
import { one, run } from "../src/server/store.ts";
import { TEL_LIMITS, measure, telemetry, wilson } from "../src/server/telemetry.ts";
import { harness, WS, type Harness } from "./helpers.ts";

const eid = () => randomBytes(12).toString("base64url");
const at = (h: Harness, offsetMs = 0) => new Date(h.clock.now() + offsetMs).toISOString();
const ev = {
  onboard: (h: Harness, o: Record<string, unknown> = {}) => ({ event_id: eid(), name: "onboarding_completed", at: at(h), platform: "IOS", build: "1.0.1+42", ...o }),
  journey: (h: Harness, feature = "brief", outcome = "COMPLETED", o: Record<string, unknown> = {}) => ({ event_id: eid(), name: "core_journey", feature, outcome, at: at(h), platform: "IOS", build: "1.0.1+42", ...o }),
  session: (h: Harness, outcome = "CLEAN", o: Record<string, unknown> = {}) => ({ event_id: eid(), name: "session_end", outcome, duration_ms: 90_000, at: at(h), platform: "IOS", build: "1.0.1+42", ...o }),
  error: (h: Harness, code = "PLAN_STALE", o: Record<string, unknown> = {}) => ({ event_id: eid(), name: "error", feature: "calendar", code, at: at(h), platform: "IOS", build: "1.0.1+42", ...o }),
};
const send = (h: Harness, sub: string, events: unknown[], o: { key?: string } = {}) => h.call("POST", "/v2/telemetry/events", { sub, body: { events }, key: o.key });
const ops = (h: Harness, method: "GET" | "POST", path: string, body?: unknown, sub = "dev_ops") => h.call(method, path, { sub, body });
const count = (h: Harness, table: string, where = "1 = 1", ...args: (string | number)[]) => Number(one<{ n: number }>(h.app.ctx.db, `SELECT COUNT(*) AS n FROM ${table} WHERE ${where}`, ...args)?.n);
const subjectOf = (h: Harness, user: string) => one<{ subject: string }>(h.app.ctx.db, "SELECT subject FROM tel_members WHERE workspace_id = ? AND user_id = ?", WS, user)?.subject ?? "";

async function cohort(h: Harness, label = "beta-2027-01", group = "EXTERNAL", zone = "Asia/Ho_Chi_Minh") {
  const r = await ops(h, "POST", "/v2/ops/telemetry/cohorts", { label, group, analysis_zone: zone });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return r.body.cohort_id as string;
}
async function enroll(h: Harness, cohortId: string, user: string, platform = "IOS") {
  const r = await ops(h, "POST", `/v2/ops/telemetry/cohorts/${cohortId}/members`, { user_id: user, platform });
  assert.equal(r.status, 201, JSON.stringify(r.body));
}
/** Thêm thành viên tổng hợp (không tên người thật) vào workspace mẫu, có hoặc không có đồng ý beta_telemetry. */
function addMembers(h: Harness, n: number, prefix = "beta", consent = true): string[] {
  const ids: string[] = [];
  for (let i = 1; i <= n; i++) {
    const id = `${prefix}_${String(i).padStart(2, "0")}`;
    run(h.app.ctx.db, "INSERT INTO members (workspace_id, user_id, display_name, roles, status) VALUES (?, ?, ?, ?, 'ACTIVE')", DEMO_WS, id, `Người thử ${prefix} ${i}`, JSON.stringify(["MEMBER"]));
    if (consent) grantConsentsDirect(h.app.ctx, id, ["beta_telemetry"]);
    ids.push(id);
  }
  return ids;
}

test("mô-đun đã đăng ký; sáu mã lỗi mới có câu tiếng Việt; cờ telemetry bật trong dữ liệu mẫu và tắt khi chưa đặt", async () => {
  assert.ok(MODULES.includes(telemetry));
  const h = await harness();
  try {
    for (const c of ["TELEMETRY_NOT_ENROLLED", "TELEMETRY_EVENT_INVALID", "TELEMETRY_EVENT_TIME", "TELEMETRY_QUOTA", "TELEMETRY_COHORT_EXISTS", "TELEMETRY_ALREADY_ENROLLED"]) {
      assert.match(MESSAGES[c] ?? "", /[à-ỹ]/i, c);
      assert.equal(telemetry.errors?.[c], MESSAGES[c]);
    }
    assert.equal((await h.call("GET", "/v1/me")).body.modules.telemetry, true);
  } finally {
    await h.close();
  }
});

test("cổng thu theo thứ tự: thành viên (404) → cờ (503) → đồng ý beta_telemetry (403) → cohort (403 TELEMETRY_NOT_ENROLLED); status nói đúng lý do", async () => {
  const h = await harness();
  try {
    const status = async (sub = "dev_a") => (await h.call("GET", "/v2/telemetry/status", { sub })).body;
    assert.deepEqual(await status(), { collecting: false, reason: "CONSENT_REQUIRED", platform: null });
    assert.equal((await send(h, "dev_a", [ev.onboard(h)])).body.code, "CONSENT_REQUIRED");
    grantConsentsDirect(h.app.ctx, "dev_a", ["beta_telemetry"]);
    assert.deepEqual(await status(), { collecting: false, reason: "NOT_ENROLLED", platform: null });
    const r = await send(h, "dev_a", [ev.onboard(h)]);
    assert.equal(r.status, 403);
    assert.equal(r.body.code, "TELEMETRY_NOT_ENROLLED");
    await enroll(h, await cohort(h), "dev_a", "ANDROID");
    assert.deepEqual(await status(), { collecting: true, reason: "COLLECTING", platform: "ANDROID" });
    assert.equal((await send(h, "dev_a", [ev.onboard(h)])).status, 202);
    assert.equal((await h.call("POST", "/v1/ops/flags", { sub: "dev_ops", body: { module: "telemetry", enabled: false, reason: "dừng thu thử" } })).status, 200);
    assert.deepEqual(await status(), { collecting: false, reason: "MODULE_DISABLED", platform: "ANDROID" });
    assert.equal((await send(h, "dev_a", [ev.onboard(h)])).status, 503);
    // Vận hành viên vẫn xem được báo cáo khi cờ thu tắt.
    assert.equal((await ops(h, "GET", "/v2/ops/telemetry/report")).status, 200);
    assert.equal((await h.call("GET", "/v2/telemetry/status", { ws: "ws_khac" })).status, 404);
  } finally {
    await h.close();
  }
});

test("allowlist thuộc tính: trường lạ, giá trị sức khỏe, văn bản tự do, tên sự kiện lạ đều 400; hành trình chính ngoài năm tính năng hay MISSING_DATA ngoài Sức khỏe là 422", async () => {
  const h = await harness();
  try {
    grantConsentsDirect(h.app.ctx, "dev_a", ["beta_telemetry"]);
    await enroll(h, await cohort(h), "dev_a");
    for (const bad of [
      { ...ev.journey(h, "health"), heart_rate: 72 },
      { ...ev.journey(h), note: "đã ngủ 6 giờ" },
      { ...ev.error(h), message: "Không tải được lịch của Thử nghiệm A" },
      { ...ev.onboard(h), user_agent: "Mozilla/5.0" },
      { ...ev.onboard(h), name: "app_open" },
      { ...ev.journey(h), feature: "messages" },
      { ...ev.error(h), code: "lỗi tự do" },
      { ...ev.session(h), duration_ms: -1 },
      { ...ev.onboard(h), build: "x".repeat(40) },
    ]) {
      const r = await send(h, "dev_a", [bad]);
      assert.equal(r.status, 400, JSON.stringify(bad));
    }
    assert.equal((await send(h, "dev_a", Array.from({ length: 101 }, () => ev.onboard(h)))).status, 400, "lô quá 100");
    const r = await send(h, "dev_a", [ev.journey(h, "calendar", "MISSING_DATA")]);
    assert.equal(r.status, 422);
    assert.equal(r.body.code, "TELEMETRY_EVENT_INVALID");
    assert.equal((await send(h, "dev_a", [ev.journey(h, "health", "MISSING_DATA")])).status, 202);
    assert.equal(count(h, "tel_events"), 1);
  } finally {
    await h.close();
  }
});

test("chống trùng theo event_id, phát lại idempotent, thời điểm chỉ giữ tới phút, khoảng nhận [−7 ngày, +5 phút], hạn mức mỗi ngày", async () => {
  const h = await harness();
  try {
    grantConsentsDirect(h.app.ctx, "dev_a", ["beta_telemetry"]);
    await enroll(h, await cohort(h), "dev_a");
    const one1 = ev.journey(h, "brief", "COMPLETED", { at: "2026-11-11T09:00:42.123+07:00" });
    const k = "k".repeat(43);
    const a = await send(h, "dev_a", [one1, ev.onboard(h)], { key: k });
    assert.deepEqual([a.status, a.body], [202, { accepted: 2, duplicates: 0 }]);
    const replay = await send(h, "dev_a", [one1, ev.onboard(h)], { key: k });
    assert.equal(replay.status, 409, "cùng khóa khác thân");
    const again = await send(h, "dev_a", [one1]);
    assert.deepEqual(again.body, { accepted: 0, duplicates: 1 });
    assert.equal(one<{ at: string }>(h.app.ctx.db, "SELECT at FROM tel_events WHERE event_id = ?", one1.event_id)?.at, "2026-11-11T02:00:00.000Z");
    for (const off of [-TEL_LIMITS.pastSkewMs - 60_000, TEL_LIMITS.futureSkewMs + 60_000]) {
      const r = await send(h, "dev_a", [ev.onboard(h, { at: at(h, off) })]);
      assert.equal(r.body.code, "TELEMETRY_EVENT_TIME", String(off));
    }
    assert.equal(count(h, "tel_events"), 2, "lô có một sự kiện sai không nhận sự kiện nào");
    const s = subjectOf(h, "dev_a");
    for (let i = 0; i < TEL_LIMITS.eventsPerSubjectDay - 2; i++) run(h.app.ctx.db, "INSERT INTO tel_events (subject, event_id, name, platform, build, at, received_at) VALUES (?, ?, 'onboarding_completed', 'IOS', '1', ?, ?)", s, `fill_${i}_xxxxxxxxxxxx`, at(h), at(h));
    const q = await send(h, "dev_a", [ev.onboard(h)]);
    assert.deepEqual([q.status, q.body.code], [429, "TELEMETRY_QUOTA"]);
    h.clock.advance(DAY);
    assert.equal((await send(h, "dev_a", [ev.onboard(h)])).status, 202, "ngày mới");
  } finally {
    await h.close();
  }
});

test("ghi danh: chỉ LEDB_OPERATOR; nhãn trùng 409; người lạ 404; một người một cohort; báo cáo không có mã người dùng", async () => {
  const h = await harness();
  try {
    assert.equal((await ops(h, "POST", "/v2/ops/telemetry/cohorts", { label: "x", group: "INTERNAL", analysis_zone: "Asia/Ho_Chi_Minh" }, "dev_a")).status, 403);
    assert.equal((await ops(h, "GET", "/v2/ops/telemetry/report", undefined, "dev_a")).status, 403);
    assert.equal((await ops(h, "POST", "/v2/ops/telemetry/cohorts", { label: "Tên Người", group: "INTERNAL", analysis_zone: "Asia/Ho_Chi_Minh" })).status, 400);
    assert.equal((await ops(h, "POST", "/v2/ops/telemetry/cohorts", { label: "dogfood", group: "INTERNAL", analysis_zone: "Mars/Olympus" })).status, 400);
    const c = await cohort(h, "dogfood", "INTERNAL");
    assert.equal((await ops(h, "POST", "/v2/ops/telemetry/cohorts", { label: "dogfood", group: "EXTERNAL", analysis_zone: "Asia/Ho_Chi_Minh" })).body.code, "TELEMETRY_COHORT_EXISTS");
    assert.equal((await ops(h, "POST", `/v2/ops/telemetry/cohorts/${c}/members`, { user_id: "khong_co", platform: "IOS" })).status, 404);
    assert.equal((await ops(h, "POST", "/v2/ops/telemetry/cohorts/coh_khong-co/members", { user_id: "dev_a", platform: "IOS" })).status, 404);
    await enroll(h, c, "dev_a");
    assert.equal((await ops(h, "POST", `/v2/ops/telemetry/cohorts/${c}/members`, { user_id: "dev_a", platform: "WEB" })).body.code, "TELEMETRY_ALREADY_ENROLLED");
    const list = (await ops(h, "GET", "/v2/ops/telemetry/cohorts")).body.items;
    assert.deepEqual(list.map((x: { label: string; group: string; enrolled: number }) => [x.label, x.group, x.enrolled]), [["dogfood", "INTERNAL", 1]]);
    const rep = JSON.stringify((await ops(h, "GET", "/v2/ops/telemetry/report")).body);
    assert.ok(!rep.includes("dev_a") && !rep.includes("tsub_"), "báo cáo chỉ có số đếm");
  } finally {
    await h.close();
  }
});

// ── LNH-KPI-1 ở các mốc biên (hàm thuần) ─────────────────────────────────────────────────────────────────────────────────────

const VN = { grp: "EXTERNAL" as const, analysis_zone: "Asia/Ho_Chi_Minh" };
const E0 = "2026-12-01T01:00:00.000Z"; // 08:00 ngày 01/12 tại Hà Nội
const t = (iso: string, ms: number) => new Date(Date.parse(iso) + ms).toISOString();
const evs = (...list: [string, string, string?, string?][]) => list.map(([name, atIso, feature, outcome]) => ({ name: name as "core_journey", at: atIso, feature: feature ?? null, outcome: outcome ?? null }));

test("kích hoạt: onboarding và một hành trình chính đều trong 72 giờ từ ghi danh; chỉ mở app hay chỉ onboarding thì chưa; còn trong cửa sổ là PENDING", () => {
  const m = { enrolled_at: E0, platform: "IOS" as const };
  const later = Date.parse(E0) + 10 * DAY;
  assert.equal(measure(m, VN, true, evs(["onboarding_completed", t(E0, HOUR)], ["core_journey", t(E0, 72 * HOUR), "brief", "COMPLETED"]), later).activation, "ACTIVATED");
  assert.equal(measure(m, VN, true, evs(["onboarding_completed", t(E0, HOUR)], ["core_journey", t(E0, 72 * HOUR + 60_000), "brief", "COMPLETED"]), later).activation, "NOT_ACTIVATED");
  assert.equal(measure(m, VN, true, evs(["onboarding_completed", t(E0, HOUR)]), Date.parse(E0) + 2 * DAY).activation, "PENDING");
  assert.equal(measure(m, VN, true, evs(["core_journey", t(E0, -HOUR), "brief", "COMPLETED"], ["onboarding_completed", t(E0, HOUR)]), later).activation, "NOT_ACTIVATED", "sự kiện trước ghi danh không tính");
  const missing = measure(m, VN, false, evs(["onboarding_completed", t(E0, HOUR)], ["core_journey", t(E0, 2 * HOUR), "brief", "COMPLETED"]), later);
  assert.deepEqual([missing.activation, missing.retained[7], missing.retained[28]], [null, null, null], "thiếu telemetry: không đo, không suy ra");
  assert.equal(measure(m, VN, true, evs(["onboarding_completed", t(E0, HOUR)], ["core_journey", t(E0, 2 * HOUR), "health", "MISSING_DATA"]), later).healthMissingData, true);
});

test("D7 và D28: Ngày 1 là ngày kích hoạt theo analysis_zone; chỉ tính hành trình đúng ngày N; ngày N chưa qua hết thì chưa đủ tuổi", () => {
  const m = { enrolled_at: E0, platform: "ANDROID" as const };
  // Kích hoạt 23:30 ngày 01/12 giờ Hà Nội (16:30Z): Ngày 1 = 01/12, Ngày 7 = 07/12, Ngày 28 = 28/12 (giờ Hà Nội).
  const act = "2026-12-01T16:30:00.000Z";
  const base: [string, string, string?, string?][] = [["onboarding_completed", t(E0, HOUR)], ["core_journey", act, "calendar", "COMPLETED"]];
  const day7Start = "2026-12-06T17:00:00.000Z"; // 00:00 ngày 07/12 tại Hà Nội
  const day8Start = "2026-12-07T17:00:00.000Z";
  const r1 = measure(m, VN, true, evs(...base, ["core_journey", day7Start, "brief", "COMPLETED"]), Date.parse(day8Start));
  assert.deepEqual([r1.activation, r1.retained[7], r1.retained[28]], ["ACTIVATED", true, "NOT_AGED"]);
  assert.equal(measure(m, VN, true, evs(...base, ["core_journey", day7Start, "brief", "COMPLETED"]), Date.parse(day8Start) - 1).retained[7], "NOT_AGED", "ngày 7 chưa hết");
  assert.equal(measure(m, VN, true, evs(...base, ["core_journey", t(day7Start, -60_000), "brief", "COMPLETED"]), Date.parse(day8Start)).retained[7], false, "23:59 ngày 6 không phải ngày 7");
  assert.equal(measure(m, VN, true, evs(...base, ["core_journey", t(day8Start, 0), "brief", "COMPLETED"]), Date.parse(day8Start) + DAY).retained[7], false, "ngày 8 không thay ngày 7");
  // Cùng các thời điểm, analysis_zone UTC: kích hoạt 16:30Z ngày 01/12 → Ngày 7 = 07/12 UTC; 17:00Z ngày 06/12 là ngày 6.
  assert.equal(measure(m, { grp: "EXTERNAL", analysis_zone: "UTC" }, true, evs(...base, ["core_journey", day7Start, "brief", "COMPLETED"]), Date.parse(day8Start) + DAY).retained[7], false);
  const d28 = "2026-12-27T17:00:00.000Z"; // 00:00 ngày 28/12 tại Hà Nội
  const r28 = measure(m, VN, true, evs(...base, ["core_journey", d28, "inbox", "COMPLETED"]), Date.parse(d28) + DAY);
  assert.deepEqual([r28.retained[7], r28.retained[28]], [false, true]);
});

test("khoảng tin cậy Wilson 95 %", () => {
  assert.deepEqual(wilson(7, 10), [0.397, 0.892]);
  assert.deepEqual(wilson(0, 5), [0, 0.434]);
  assert.deepEqual(wilson(20, 20), [0.839, 1]);
  assert.equal(wilson(0, 0), null);
});

test("báo cáo end-to-end: mẫu số, thiếu telemetry, chưa đủ ngày, D7 theo cohort, nhóm và nền tảng; ô nhỏ bị ẩn kèm ẩn bù; dogfood tính riêng; phiên không crash theo build", async () => {
  const h = await harness({ at: "2026-12-01T01:00:00.000Z" });
  try {
    const beta = await cohort(h, "beta-2027-01", "EXTERNAL");
    const dog = await cohort(h, "dogfood-2026-12", "INTERNAL");
    const ios = addMembers(h, 6, "ios");
    const android = addMembers(h, 5, "and");
    const web = addMembers(h, 2, "web");
    const noConsent = addMembers(h, 2, "khong", false);
    const inner = addMembers(h, 3, "noi");
    for (const u of ios) await enroll(h, beta, u, "IOS");
    for (const u of android) await enroll(h, beta, u, "ANDROID");
    for (const u of web) await enroll(h, beta, u, "WEB");
    for (const u of noConsent) await enroll(h, beta, u, "ANDROID");
    for (const u of inner) await enroll(h, dog, u, "IOS");
    // Ngày 1: mọi người có đồng ý onboarding và xem Bản tóm tắt, trừ ios_06 chỉ onboarding.
    for (const u of [...ios, ...android, ...web, ...inner]) {
      const p = u.startsWith("and") ? "ANDROID" : u.startsWith("web") ? "WEB" : "IOS";
      const list: unknown[] = [ev.onboard(h, { platform: p }), ev.session(h, u === "ios_01" ? "CRASH" : "CLEAN", { platform: p })];
      if (u !== "ios_06") list.push(ev.journey(h, "brief", "COMPLETED", { platform: p }));
      assert.equal((await send(h, u, list)).status, 202, u);
    }
    // Ngày 7: ba người iOS, bốn người Android, một web, một nội bộ quay lại.
    h.clock.advance(6 * DAY);
    for (const u of ["ios_01", "ios_02", "ios_03", "and_01", "and_02", "and_03", "and_04", "web_01", "noi_01"]) assert.equal((await send(h, u, [ev.journey(h, "home")])).status, 202);
    // Giữa ngày 7: chưa ai đủ tuổi D7.
    let rep = (await ops(h, "GET", "/v2/ops/telemetry/report")).body;
    let all = rep.cohorts.find((c: { label: string }) => c.label === "beta-2027-01").rows.find((r: { platform: string }) => r.platform === "ALL");
    assert.deepEqual([all.enrolled, all.telemetry_opted_in, all.telemetry_missing, all.activated, all.not_activated], [15, 13, 2, 12, 1]);
    assert.deepEqual([all.d7.eligible, all.d7.not_yet_aged, all.d7.rate], [0, 12, null]);
    // Qua ngày 8: D7 đủ tuổi.
    h.clock.advance(DAY);
    rep = (await ops(h, "GET", "/v2/ops/telemetry/report")).body;
    assert.equal(rep.definitions_version, "LNH-KPI-1");
    const rows = rep.cohorts.find((c: { label: string }) => c.label === "beta-2027-01").rows;
    const by = (p: string) => rows.find((r: { platform: string }) => r.platform === p);
    all = by("ALL");
    assert.deepEqual([all.d7.eligible, all.d7.retained, all.d7.not_yet_aged, all.d7.rate], [12, 8, 0, 0.667]);
    assert.deepEqual([all.d7.ci95_low, all.d7.ci95_high], wilson(8, 12));
    assert.deepEqual([all.d28.eligible, all.d28.not_yet_aged], [0, 12]);
    assert.deepEqual([by("ANDROID").enrolled, by("ANDROID").telemetry_missing, by("ANDROID").d7.eligible, by("ANDROID").d7.retained], [7, 2, 5, 4], "người thiếu telemetry nằm trong mẫu số ghi danh, không trong mẫu số D7");
    assert.deepEqual(by("WEB"), { platform: "WEB", suppressed: true }, "2 người: ẩn");
    assert.deepEqual(by("IOS"), { platform: "IOS", suppressed: true }, "ẩn bù: nếu không, ALL trừ ANDROID ra được WEB");
    // Dogfood (3 người) tính riêng và bị ẩn; nhóm EXTERNAL không gộp người nội bộ.
    assert.ok(rep.cohorts.find((c: { label: string }) => c.label === "dogfood-2026-12").rows.every((r: { suppressed: boolean }) => r.suppressed));
    const ext = rep.groups.find((g: { group: string }) => g.group === "EXTERNAL").rows.find((r: { platform: string }) => r.platform === "ALL");
    assert.equal(ext.enrolled, 15);
    // Phiên không crash: build có 6 người iOS + 3 nội bộ là hai nhóm riêng; nhóm nội bộ 3 người bị ẩn.
    const st = rep.stability.find((s: { group: string; platform: string }) => s.group === "EXTERNAL" && s.platform === "IOS");
    assert.deepEqual([st.sessions, st.crashed, st.crash_free_rate], [6, 1, 0.8333]);
    assert.equal(rep.stability.find((s: { group: string; platform: string }) => s.group === "INTERNAL").suppressed, true);
  } finally {
    await h.close();
  }
});

test("ẩn bù: khi chỉ một nền tảng dưới ngưỡng, nền tảng nhỏ nhất còn lại cũng bị ẩn", async () => {
  const h = await harness();
  try {
    const c = await cohort(h);
    for (const u of addMembers(h, 6, "ios")) await enroll(h, c, u, "IOS");
    for (const u of addMembers(h, 5, "and")) await enroll(h, c, u, "ANDROID");
    for (const u of addMembers(h, 1, "web")) await enroll(h, c, u, "WEB");
    const rows = (await ops(h, "GET", "/v2/ops/telemetry/report")).body.cohorts[0].rows;
    assert.deepEqual(rows.map((r: { platform: string; suppressed: boolean }) => [r.platform, r.suppressed]), [["ALL", false], ["IOS", false], ["ANDROID", true], ["WEB", true]]);
  } finally {
    await h.close();
  }
});

test("rút đồng ý: xóa sự kiện đã nhận, ngừng thu, người đó thành thiếu telemetry; restore rồi nạp sổ thu hồi thì sự kiện không sống lại", async () => {
  const h = await harness();
  try {
    grantConsentsDirect(h.app.ctx, "dev_a", ["beta_telemetry"]);
    await enroll(h, await cohort(h), "dev_a");
    assert.equal((await send(h, "dev_a", [ev.onboard(h), ev.journey(h)])).status, 202);
    const backupPath = join(h.dir, "truoc-rut.db");
    backupLedger(h.app.ctx, backupPath);
    assert.equal((await h.call("POST", "/v1/consents/beta_telemetry/withdraw", { sub: "dev_a" })).status, 200);
    const s = subjectOf(h, "dev_a");
    assert.equal(count(h, "tel_events", "subject = ?", s), 0);
    assert.equal(count(h, "tel_members", "user_id = 'dev_a'"), 1, "ghi danh còn để đếm thiếu telemetry");
    assert.equal((await send(h, "dev_a", [ev.onboard(h)])).body.code, "CONSENT_REQUIRED");
    assert.equal((await h.call("GET", "/v1/me", { sub: "dev_a" })).status, 200, "vẫn dùng app bình thường");
    h.app.close();
    restoreLedgerFile(backupPath, join(h.dir, "ledger.db"));
    await h.restart();
    assert.equal(count(h, "tel_events", "subject = ?", s), 2, "bản restore còn sự kiện cũ");
    applyRevocations(h.app.ctx);
    assert.equal(count(h, "tel_events", "subject = ?", s), 0);
  } finally {
    await h.close();
  }
});

test("quyền chủ thể dữ liệu: tệp xuất có ghi danh và sự kiện của chính người đó; DELETE xóa hết kể cả dấu chống lặp; restore rồi nạp sổ thu hồi thì vẫn mất", async () => {
  const h = await harness();
  try {
    grantConsentsDirect(h.app.ctx, "dev_a", ["beta_telemetry"]);
    grantConsentsDirect(h.app.ctx, "dev_b", ["beta_telemetry"]);
    const c = await cohort(h);
    await enroll(h, c, "dev_a");
    await enroll(h, c, "dev_b", "WEB");
    await send(h, "dev_a", [ev.onboard(h)]);
    await send(h, "dev_b", [ev.onboard(h, { platform: "WEB" }), ev.error(h, "NETWORK", { platform: "WEB" })]);
    const ex = await h.call("POST", "/v1/privacy/requests", { sub: "dev_b", body: { type: "EXPORT" } });
    assert.equal(ex.status, 202, JSON.stringify(ex.body));
    const part = (await h.call("GET", ex.body.export.path, { sub: "dev_b" })).body.modules.telemetry;
    assert.deepEqual(Object.keys(part).sort(), ["enrollment", "events", "scope"]);
    assert.deepEqual(part.enrollment, { cohort_label: "beta-2027-01", group: "EXTERNAL", platform: "WEB", enrolled_day: "2026-11-11" });
    assert.deepEqual(part.events.map((e: { name: string }) => e.name).sort(), ["error", "onboarding_completed"]);
    assert.ok(!JSON.stringify(part).includes("tsub_"), "không lộ bí danh");
    const backupPath = join(h.dir, "truoc-xoa.db");
    backupLedger(h.app.ctx, backupPath);
    const sb = subjectOf(h, "dev_b");
    assert.equal((await h.call("POST", "/v1/privacy/requests", { sub: "dev_b", body: { type: "DELETE" } })).status, 202);
    const gone = () => {
      assert.equal(count(h, "tel_events", "subject = ?", sb) + count(h, "tel_members", "user_id = 'dev_b'"), 0);
      assert.equal(count(h, "idem_keys", "actor = 'dev_b' AND route LIKE '/v2/telemetry/%'"), 0);
      assert.equal(count(h, "tel_members", "user_id = 'dev_a'"), 1, "dữ liệu của người khác giữ nguyên");
    };
    gone();
    h.app.close();
    restoreLedgerFile(backupPath, join(h.dir, "ledger.db"));
    await h.restart();
    assert.equal(count(h, "tel_members", "user_id = 'dev_b'"), 1, "bản restore còn dữ liệu cũ");
    applyRevocations(h.app.ctx);
    gone();
  } finally {
    await h.close();
  }
});

test("sự kiện thô bị dọn sau 120 ngày kể từ lúc nhận; ghi danh còn", async () => {
  const h = await harness();
  try {
    grantConsentsDirect(h.app.ctx, "dev_a", ["beta_telemetry"]);
    await enroll(h, await cohort(h), "dev_a");
    await send(h, "dev_a", [ev.onboard(h)]);
    h.clock.advance(TEL_LIMITS.retentionMs - HOUR);
    await h.app.tick();
    assert.equal(count(h, "tel_events"), 1);
    h.clock.advance(2 * HOUR);
    await h.app.tick();
    assert.equal(count(h, "tel_events"), 0);
    assert.equal(count(h, "tel_members"), 1);
  } finally {
    await h.close();
  }
});
