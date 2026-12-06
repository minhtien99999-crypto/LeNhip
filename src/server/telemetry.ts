// Telemetry beta opt-in và đo cohort D7/D28 (SRS V1.1 mục 24, 25, 26; SRS V2.0 mục 13; LNH-D08, LNH-D12; LNH-T70, LNH-T71; ca T16).
//
// - Thu (LNH-T70): ứng dụng gửi lô sự kiện tối thiểu theo allowlist đóng của OpenAPI (TelemetryEventBatch): bốn tên sự kiện, mỗi
//   tên một tập trường cố định (tính năng, kết quả, mã lỗi, thời lượng, nền tảng, build, thời điểm). Không giá trị sức khỏe, không
//   nội dung, không văn bản tự do, không tên máy, user agent hay địa chỉ. Thời điểm chỉ giữ tới phút.
// - Cổng thu: thành viên (404) → cờ `telemetry` (503, kill switch) → đồng ý `beta_telemetry` còn hiệu lực (403 CONSENT_REQUIRED) →
//   đã được ghi vào một cohort (403 TELEMETRY_NOT_ENROLLED). Ứng dụng hỏi GET /v2/telemetry/status trước khi gửi; không đồng ý thì
//   ứng dụng vẫn dùng bình thường (SRS mục 26).
// - Bí danh: sự kiện chỉ gắn với `subject` ngẫu nhiên của lần ghi danh, không mang mã người dùng; báo cáo chỉ có số đếm.
// - Rút đồng ý: xóa sự kiện đã nhận của người đó, giữ dòng ghi danh để người đó được đếm là «thiếu telemetry», không bị coi là
//   đã dùng hay không dùng (SRS mục 26). Dòng rút vào sổ thu hồi của lõi, nên bản restore cũ không làm sự kiện sống lại.
// - Đo (LNH-T71, định nghĩa LNH-KPI-1): kích hoạt = xong onboarding và ít nhất một hành trình chính trong 72 giờ kể từ ghi danh;
//   Ngày 1 là ngày kích hoạt theo analysis_zone của cohort; DN = có hành trình chính đúng ngày N, chỉ tính trên người đã kích hoạt
//   và đã qua hết ngày N («đủ tuổi»). Mở app đơn lẻ không là hành trình chính. Báo mẫu số, số chưa đủ ngày, khoảng tin cậy Wilson
//   95 %, nhóm INTERNAL/EXTERNAL, nền tảng; ô dưới 5 người bị ẩn, kèm ẩn bù khi chỉ một ô cùng tầng bị ẩn.
// - Dữ liệu thô giữ 120 ngày tính từ lúc nhận (đề xuất, chờ CLO quyết ở LNH-Q22).
//
// Chưa có (nói rõ): ứng dụng iOS/Android gửi sự kiện (LNH-D01, LNH-D02), xuất OpenTelemetry, cảnh báo và on-call (LNH-D08),
// script baseline 7 ngày, CSAT và hỗ trợ (SRS mục 25, 26).
import { DAY, HOUR } from "../core/clock.ts";
import { uuid } from "../core/crypto.ts";
import { ApiError } from "../core/errors.ts";
import { addDays, isValidZone, localDate, parseInstant } from "../../web/shared/zone.js";
import type { Call, Route } from "./api.ts";
import { consentGranted, isActiveMember, member, requireMember, requireRole, roles } from "./authority.ts";
import { type Ctx, nowIso } from "./context.ts";
import type { Stored } from "./idempotency.ts";
import type { ServerModule } from "./modules.ts";
import { all, audit, one, run, tx } from "./store.ts";

export const TEL_LIMITS = {
  activationWindowMs: 72 * HOUR,
  pastSkewMs: 7 * DAY,
  futureSkewMs: 5 * 60_000,
  eventsPerSubjectDay: 1000,
  retentionMs: 120 * DAY,
  minCell: 5,
} as const;

export const KPI_VERSION = "LNH-KPI-1";
export const CORE_FEATURES = ["brief", "calendar", "home", "health", "inbox"] as const;
export const PLATFORMS = ["IOS", "ANDROID", "WEB"] as const;
export const GROUPS = ["INTERNAL", "EXTERNAL"] as const;
const OPERATOR = "LEDB_OPERATOR";
const PURPOSE = "beta_telemetry" as const;
const IDEM_PREFIXES = ["/v2/telemetry/", "/v2/ops/telemetry/"];

type Platform = (typeof PLATFORMS)[number];
type Group = (typeof GROUPS)[number];

interface CohortRow {
  id: string;
  workspace_id: string;
  label: string;
  grp: Group;
  analysis_zone: string;
  created_by: string;
  created_at: string;
}

interface MemberRow {
  workspace_id: string;
  user_id: string;
  cohort_id: string;
  platform: Platform;
  subject: string;
  enrolled_at: string;
}

interface EventRow {
  subject: string;
  event_id: string;
  name: "onboarding_completed" | "core_journey" | "session_end" | "error";
  feature: string | null;
  outcome: string | null;
  code: string | null;
  duration_ms: number | null;
  platform: Platform;
  build: string;
  at: string;
  received_at: string;
}

interface EventIn {
  event_id: string;
  name: EventRow["name"];
  at: string;
  platform: Platform;
  build: string;
  feature?: string;
  outcome?: string;
  code?: string;
  duration_ms?: number;
}

const iso = (ms: number) => new Date(ms).toISOString();
const minute = (ms: number) => iso(Math.floor(ms / 60_000) * 60_000);
const enrollmentOf = (ctx: Ctx, ws: string, user: string) => one<MemberRow>(ctx.db, "SELECT * FROM tel_members WHERE workspace_id = ? AND user_id = ?", ws, user);
const cohortOf = (ctx: Ctx, ws: string, id: string) => one<CohortRow>(ctx.db, "SELECT * FROM tel_cohorts WHERE id = ? AND workspace_id = ?", id, ws);

// ── Cổng ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

type Reason = "COLLECTING" | "MODULE_DISABLED" | "CONSENT_REQUIRED" | "NOT_ENROLLED";

/** Lý do thu hay không thu cho một thành viên, theo đúng thứ tự cổng của POST. */
function reasonFor(ctx: Ctx, ws: string, user: string): Reason {
  if (!ctx.control.moduleOn("telemetry")) return "MODULE_DISABLED";
  if (!consentGranted(ctx, ws, user, PURPOSE)) return "CONSENT_REQUIRED";
  if (!enrollmentOf(ctx, ws, user)) return "NOT_ENROLLED";
  return "COLLECTING";
}

function requireCollecting(c: Call): MemberRow {
  requireMember(c.d.ctx, c.ws, c.p.sub);
  const r = reasonFor(c.d.ctx, c.ws, c.p.sub);
  if (r === "MODULE_DISABLED") throw new ApiError(503, "MODULE_DISABLED");
  if (r === "CONSENT_REQUIRED") throw new ApiError(403, "CONSENT_REQUIRED");
  if (r === "NOT_ENROLLED") throw new ApiError(403, "TELEMETRY_NOT_ENROLLED");
  return enrollmentOf(c.d.ctx, c.ws, c.p.sub) as MemberRow;
}

/** Vận hành viên LeDB xem và ghi danh cả khi cờ thu đang tắt (cờ chỉ dừng việc thu). */
function requireOperator(c: Call) {
  requireRole(requireMember(c.d.ctx, c.ws, c.p.sub), OPERATOR);
}
const isOperator = (c: Call) => {
  const m = member(c.d.ctx, c.ws, c.p.sub);
  return !!m && m.status === "ACTIVE" && roles(m).includes(OPERATOR);
};

// ── Thu sự kiện ───────────────────────────────────────────────────────────────────────────────────────────────────────────────

function status(c: Call): Stored {
  requireMember(c.d.ctx, c.ws, c.p.sub);
  const reason = reasonFor(c.d.ctx, c.ws, c.p.sub);
  const e = enrollmentOf(c.d.ctx, c.ws, c.p.sub);
  return { status: 200, body: { collecting: reason === "COLLECTING", reason, platform: e?.platform ?? null } };
}

/**
 * Ràng buộc giữa các trường mà schema đóng chưa nói hết: hành trình chính chỉ thuộc năm tính năng chính; MISSING_DATA chỉ cho Sức
 * khỏe (màn thiếu dữ liệu và hướng dẫn nguồn vẫn là hoàn thành hành trình, ghi riêng — SRS mục 26).
 */
function eventValid(e: EventIn): boolean {
  if (e.name === "core_journey") return (CORE_FEATURES as readonly string[]).includes(e.feature ?? "") && (e.outcome === "COMPLETED" || (e.outcome === "MISSING_DATA" && e.feature === "health"));
  return true;
}

function ingest(c: Call): Stored {
  const { ctx } = c.d;
  const m = requireCollecting(c);
  const events = (c.body as { events: EventIn[] }).events;
  const now = ctx.clock.now();
  for (const e of events) {
    if (!eventValid(e)) throw new ApiError(422, "TELEMETRY_EVENT_INVALID");
    const at = parseInstant(e.at);
    if (Number.isNaN(at) || at < now - TEL_LIMITS.pastSkewMs || at > now + TEL_LIMITS.futureSkewMs) throw new ApiError(422, "TELEMETRY_EVENT_TIME");
  }
  const dayStart = iso(Math.floor(now / DAY) * DAY);
  const today = Number(one<{ n: number }>(ctx.db, "SELECT COUNT(*) AS n FROM tel_events WHERE subject = ? AND received_at >= ?", m.subject, dayStart)?.n ?? 0);
  if (today + events.length > TEL_LIMITS.eventsPerSubjectDay) throw new ApiError(429, "TELEMETRY_QUOTA", { retryable: true });
  const received = minute(now);
  let accepted = 0;
  for (const e of events) {
    const r = run(ctx.db, `INSERT OR IGNORE INTO tel_events (subject, event_id, name, feature, outcome, code, duration_ms, platform, build, at, received_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`, m.subject, e.event_id, e.name, e.feature ?? null, e.outcome ?? null, e.code ?? null, e.duration_ms ?? null,
      e.platform, e.build, minute(parseInstant(e.at)), received);
    accepted += Number(r.changes);
  }
  return { status: 202, body: { accepted, duplicates: events.length - accepted } };
}

// ── Cohort (vận hành viên) ────────────────────────────────────────────────────────────────────────────────────────────────────

const cohortView = (ctx: Ctx, r: CohortRow) => ({
  cohort_id: r.id, label: r.label, group: r.grp, analysis_zone: r.analysis_zone, created_at: r.created_at,
  enrolled: Number(one<{ n: number }>(ctx.db, "SELECT COUNT(*) AS n FROM tel_members WHERE cohort_id = ?", r.id)?.n ?? 0),
});

function listCohorts(c: Call): Stored {
  requireOperator(c);
  const rows = all<CohortRow>(c.d.ctx.db, "SELECT * FROM tel_cohorts WHERE workspace_id = ? ORDER BY created_at, id", c.ws);
  return { status: 200, body: { items: rows.map((r) => cohortView(c.d.ctx, r)) } };
}

function createCohort(c: Call): Stored {
  const { ctx } = c.d;
  requireOperator(c);
  const b = c.body as { label: string; group: Group; analysis_zone: string };
  if (!isValidZone(b.analysis_zone)) throw new ApiError(400, "SCHEMA_INVALID");
  return tx(ctx.db, () => {
    if (one(ctx.db, "SELECT 1 FROM tel_cohorts WHERE workspace_id = ? AND label = ?", c.ws, b.label)) throw new ApiError(409, "TELEMETRY_COHORT_EXISTS");
    const at = nowIso(ctx);
    const id = `coh_${uuid()}`;
    run(ctx.db, "INSERT INTO tel_cohorts (id, workspace_id, label, grp, analysis_zone, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)", id, c.ws, b.label, b.group, b.analysis_zone, c.p.sub, at);
    audit(ctx.db, at, { workspace_id: c.ws, actor: c.p.sub, action: "telemetry.cohort.create", target: id, request_id: c.requestId, data: { group: b.group } });
    return { status: 201, body: cohortView(ctx, cohortOf(ctx, c.ws, id) as CohortRow), resource: { type: "tel_cohort", id } };
  });
}

function enroll(c: Call): Stored {
  const { ctx } = c.d;
  requireOperator(c);
  const b = c.body as { user_id: string; platform: Platform };
  return tx(ctx.db, () => {
    const cohort = cohortOf(ctx, c.ws, c.params.cohort_id);
    if (!cohort || !isActiveMember(ctx, c.ws, b.user_id)) throw new ApiError(404, "NOT_FOUND");
    if (enrollmentOf(ctx, c.ws, b.user_id)) throw new ApiError(409, "TELEMETRY_ALREADY_ENROLLED");
    const at = nowIso(ctx);
    run(ctx.db, "INSERT INTO tel_members (workspace_id, user_id, cohort_id, platform, subject, enrolled_at) VALUES (?, ?, ?, ?, ?, ?)",
      c.ws, b.user_id, cohort.id, b.platform, `tsub_${uuid()}`, at);
    audit(ctx.db, at, { workspace_id: c.ws, actor: c.p.sub, action: "telemetry.enroll", target: cohort.id, request_id: c.requestId, data: { platform: b.platform } });
    return { status: 201, body: { cohort_id: cohort.id, platform: b.platform, enrolled_at: at }, resource: { type: "tel_cohort", id: cohort.id } };
  });
}

// ── Đo (LNH-KPI-1) ────────────────────────────────────────────────────────────────────────────────────────────────────────────

/** Kết quả đo của một người tại thời điểm báo cáo. Không rời mô-đun: báo cáo chỉ có số đếm. */
export interface MemberOutcome {
  group: Group;
  platform: Platform;
  optedIn: boolean;
  /** "ACTIVATED" | "PENDING" (còn trong 72 giờ) | "NOT_ACTIVATED"; null khi thiếu telemetry. */
  activation: "ACTIVATED" | "PENDING" | "NOT_ACTIVATED" | null;
  /** Theo N ∈ {7, 28}: null khi chưa kích hoạt; "NOT_AGED" khi ngày N chưa qua hết; còn lại true/false. */
  retained: Record<7 | 28, boolean | "NOT_AGED" | null>;
  healthMissingData: boolean;
}

/**
 * Đo một người theo LNH-KPI-1. `events` là mọi sự kiện đã nhận của người đó. Hàm thuần, xuất ra để kiểm thử từng mốc biên.
 */
export function measure(m: { enrolled_at: string; platform: Platform }, cohort: { grp: Group; analysis_zone: string }, optedIn: boolean, events: Pick<EventRow, "name" | "feature" | "outcome" | "at">[], now: number): MemberOutcome {
  const base: MemberOutcome = { group: cohort.grp, platform: m.platform, optedIn, activation: null, retained: { 7: null, 28: null }, healthMissingData: false };
  if (!optedIn) return base;
  const start = parseInstant(m.enrolled_at);
  const deadline = start + TEL_LIMITS.activationWindowMs;
  const after = events.map((e) => ({ ...e, t: parseInstant(e.at) })).filter((e) => e.t >= Math.floor(start / 60_000) * 60_000).sort((a, b) => a.t - b.t);
  const journeys = after.filter((e) => e.name === "core_journey");
  base.healthMissingData = journeys.some((e) => e.feature === "health" && e.outcome === "MISSING_DATA");
  const onboard = after.find((e) => e.name === "onboarding_completed");
  const first = journeys[0];
  if (!onboard || !first || onboard.t > deadline || first.t > deadline) {
    base.activation = now < deadline ? "PENDING" : "NOT_ACTIVATED";
    return base;
  }
  base.activation = "ACTIVATED";
  const zone = cohort.analysis_zone;
  const day1 = localDate(Math.max(onboard.t, first.t), zone);
  const today = localDate(now, zone);
  const days = new Set(journeys.map((e) => localDate(e.t, zone)));
  for (const n of [7, 28] as const) {
    const dayN = addDays(day1, n - 1);
    base.retained[n] = today > dayN ? days.has(dayN) : "NOT_AGED";
  }
  return base;
}

/** Khoảng tin cậy Wilson 95 % của tỷ lệ x/n, làm tròn 3 chữ số. */
export function wilson(x: number, n: number): [number, number] | null {
  if (n <= 0) return null;
  const z = 1.959964;
  const p = x / n;
  const d = 1 + (z * z) / n;
  const centre = (p + (z * z) / (2 * n)) / d;
  const half = (z * Math.sqrt((p * (1 - p)) / n + (z * z) / (4 * n * n))) / d;
  const r = (v: number) => Math.round(v * 1000) / 1000;
  return [r(Math.max(0, centre - half)), r(Math.min(1, centre + half))];
}

function cell(list: MemberOutcome[], n: 7 | 28) {
  const activated = list.filter((o) => o.activation === "ACTIVATED");
  const aged = activated.filter((o) => o.retained[n] !== "NOT_AGED");
  const retained = aged.filter((o) => o.retained[n] === true).length;
  const ci = wilson(retained, aged.length);
  return {
    eligible: aged.length, retained, not_yet_aged: activated.length - aged.length,
    rate: aged.length ? Math.round((retained / aged.length) * 1000) / 1000 : null, ci95_low: ci?.[0] ?? null, ci95_high: ci?.[1] ?? null,
  };
}

function row(platform: Platform | "ALL", list: MemberOutcome[]) {
  const opted = list.filter((o) => o.optedIn);
  return {
    platform, suppressed: false, enrolled: list.length, telemetry_opted_in: opted.length, telemetry_missing: list.length - opted.length,
    activated: opted.filter((o) => o.activation === "ACTIVATED").length, activation_pending: opted.filter((o) => o.activation === "PENDING").length,
    not_activated: opted.filter((o) => o.activation === "NOT_ACTIVATED").length, health_missing_data_members: opted.filter((o) => o.healthMissingData).length,
    d7: cell(list, 7), d28: cell(list, 28),
  };
}

type Row = ReturnType<typeof row> | { platform: Platform | "ALL"; suppressed: true };

/**
 * Một tầng của bảng: dòng ALL và một dòng mỗi nền tảng có người. Dòng dưới ngưỡng bị ẩn; nếu chỉ đúng một dòng nền tảng bị ẩn
 * trong khi ALL hiện, dòng nền tảng nhỏ nhất còn lại cũng bị ẩn để không trừ ra được (ẩn bù).
 */
function table(list: MemberOutcome[]): Row[] {
  const small = (l: MemberOutcome[]) => l.length < TEL_LIMITS.minCell;
  const hide = (p: Platform | "ALL"): Row => ({ platform: p, suppressed: true });
  const parts = PLATFORMS.map((p) => [p, list.filter((o) => o.platform === p)] as const).filter(([, l]) => l.length > 0);
  if (small(list)) return [hide("ALL"), ...parts.map(([p]) => hide(p))];
  const hidden = new Set(parts.filter(([, l]) => small(l)).map(([p]) => p));
  if (hidden.size === 1) {
    const next = parts.filter(([p]) => !hidden.has(p)).sort((a, b) => a[1].length - b[1].length)[0];
    if (next) hidden.add(next[0]);
  }
  return [row("ALL", list), ...parts.map(([p, l]) => (hidden.has(p) ? hide(p) : row(p, l)))];
}

function stability(ctx: Ctx, ws: string) {
  const rows = all<{ grp: Group; platform: Platform; build: string; sessions: number; crashed: number; errors: number; subjects: number }>(ctx.db,
    `SELECT c.grp AS grp, e.platform AS platform, e.build AS build,
       SUM(e.name = 'session_end') AS sessions, SUM(e.name = 'session_end' AND e.outcome = 'CRASH') AS crashed, SUM(e.name = 'error') AS errors,
       COUNT(DISTINCT e.subject) AS subjects
     FROM tel_events e JOIN tel_members m ON m.subject = e.subject JOIN tel_cohorts c ON c.id = m.cohort_id
     WHERE m.workspace_id = ? AND e.name IN ('session_end','error') GROUP BY c.grp, e.platform, e.build ORDER BY c.grp, e.platform, e.build`, ws);
  return rows.map((r) => {
    if (r.subjects < TEL_LIMITS.minCell) return { group: r.grp, platform: r.platform, build: r.build, suppressed: true };
    const sessions = Number(r.sessions);
    const codes = all<{ code: string; n: number }>(ctx.db,
      `SELECT e.code AS code, COUNT(*) AS n FROM tel_events e JOIN tel_members m ON m.subject = e.subject JOIN tel_cohorts c ON c.id = m.cohort_id
       WHERE m.workspace_id = ? AND c.grp = ? AND e.platform = ? AND e.build = ? AND e.name = 'error' GROUP BY e.code ORDER BY n DESC, e.code LIMIT 10`, ws, r.grp, r.platform, r.build);
    return {
      group: r.grp, platform: r.platform, build: r.build, suppressed: false, sessions, crashed: Number(r.crashed),
      crash_free_rate: sessions ? Math.round(((sessions - Number(r.crashed)) / sessions) * 10000) / 10000 : null,
      errors: Number(r.errors), error_codes: codes.map((x) => ({ code: x.code, count: Number(x.n) })),
    };
  });
}

/** Mọi người đã ghi danh trong workspace, đã đo. Đồng ý đọc tại thời điểm báo cáo. */
function outcomes(ctx: Ctx, ws: string, now: number) {
  const cohorts = all<CohortRow>(ctx.db, "SELECT * FROM tel_cohorts WHERE workspace_id = ? ORDER BY created_at, id", ws);
  return cohorts.map((c) => {
    const members = all<MemberRow>(ctx.db, "SELECT * FROM tel_members WHERE cohort_id = ? ORDER BY enrolled_at, subject", c.id);
    const list = members.map((m) => {
      const opted = consentGranted(ctx, ws, m.user_id, PURPOSE);
      const events = opted ? all<EventRow>(ctx.db, "SELECT name, feature, outcome, at FROM tel_events WHERE subject = ? AND name IN ('onboarding_completed','core_journey')", m.subject) : [];
      return measure(m, c, opted, events, now);
    });
    return { cohort: c, list };
  });
}

function report(c: Call): Stored {
  const { ctx } = c.d;
  requireOperator(c);
  const now = ctx.clock.now();
  const per = outcomes(ctx, c.ws, now);
  return {
    status: 200,
    body: {
      generated_at: iso(now), definitions_version: KPI_VERSION, min_cell: TEL_LIMITS.minCell,
      cohorts: per.map(({ cohort, list }) => ({ cohort_id: cohort.id, label: cohort.label, group: cohort.grp, analysis_zone: cohort.analysis_zone, rows: table(list) })),
      groups: GROUPS.map((g) => ({ group: g, rows: table(per.flatMap((x) => x.list).filter((o) => o.group === g)) })),
      stability: stability(ctx, c.ws),
    },
  };
}

// ── Lưu giữ, xuất, xóa, rút đồng ý ───────────────────────────────────────────────────────────────────────────────────────────

function sweep(ctx: Ctx, now: number) {
  run(ctx.db, "DELETE FROM tel_events WHERE received_at < ?", iso(now - TEL_LIMITS.retentionMs));
}

/** Xóa sự kiện đã nhận tới thời điểm `at` (gồm cả phút đó) của một người. Trả số dòng đã xóa. */
function dropEvents(ctx: Ctx, ws: string, user: string, at: string): number {
  const m = enrollmentOf(ctx, ws, user);
  if (!m) return 0;
  return Number(run(ctx.db, "DELETE FROM tel_events WHERE subject = ? AND received_at <= ?", m.subject, at).changes);
}

function exportFor(ctx: Ctx, ws: string, user: string) {
  const m = enrollmentOf(ctx, ws, user);
  if (!m) return undefined;
  const c = cohortOf(ctx, ws, m.cohort_id) as CohortRow;
  const events = all<EventRow>(ctx.db, "SELECT * FROM tel_events WHERE subject = ? ORDER BY at, event_id", m.subject).map((e) => ({
    event_id: e.event_id, name: e.name, feature: e.feature, outcome: e.outcome, code: e.code, duration_ms: e.duration_ms, platform: e.platform, build: e.build, at: e.at,
  }));
  return {
    scope: "Ghi danh cohort beta và sự kiện telemetry tối thiểu của chính người này (gắn với bí danh, không giá trị sức khỏe, không nội dung).",
    enrollment: { cohort_label: c.label, group: c.grp, platform: m.platform, enrolled_day: m.enrolled_at.slice(0, 10) },
    events,
  };
}

function deleteFor(ctx: Ctx, ws: string, user: string) {
  const m = enrollmentOf(ctx, ws, user);
  if (m) run(ctx.db, "DELETE FROM tel_events WHERE subject = ?", m.subject);
  run(ctx.db, "DELETE FROM tel_members WHERE workspace_id = ? AND user_id = ?", ws, user);
  for (const p of IDEM_PREFIXES) run(ctx.db, "DELETE FROM idem_keys WHERE workspace_id = ? AND actor = ? AND substr(route, 1, ?) = ?", ws, user, p.length, p);
}

// ── Route ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

const ROUTES: Route[] = [
  { method: "GET", path: "/v2/telemetry/status", handler: status },
  {
    method: "POST", path: "/v2/telemetry/events", schema: "TelemetryEventBatch", handler: ingest,
    readable: (c) => isActiveMember(c.d.ctx, c.ws, c.p.sub) && reasonFor(c.d.ctx, c.ws, c.p.sub) === "COLLECTING",
  },
  { method: "GET", path: "/v2/ops/telemetry/cohorts", handler: listCohorts },
  { method: "POST", path: "/v2/ops/telemetry/cohorts", schema: "TelemetryCohortCreate", handler: createCohort, readable: (c, r) => isOperator(c) && !!r && !!cohortOf(c.d.ctx, c.ws, r.id) },
  { method: "POST", path: "/v2/ops/telemetry/cohorts/{cohort_id}/members", schema: "TelemetryEnrollment", handler: enroll, readable: (c, r) => isOperator(c) && !!r && !!cohortOf(c.d.ctx, c.ws, r.id) },
  { method: "GET", path: "/v2/ops/telemetry/report", handler: report },
];

export const telemetry: ServerModule = {
  name: "telemetry",
  routes: ROUTES,
  errors: {
    TELEMETRY_NOT_ENROLLED: "Tài khoản này chưa thuộc nhóm thử nghiệm nào nên không gửi số liệu thử nghiệm.",
    TELEMETRY_EVENT_INVALID: "Sự kiện số liệu thử nghiệm không đúng dạng cho phép.",
    TELEMETRY_EVENT_TIME: "Thời điểm của sự kiện nằm ngoài khoảng được nhận.",
    TELEMETRY_QUOTA: "Đã đủ số sự kiện được nhận trong hôm nay; thử lại vào ngày mai.",
    TELEMETRY_COHORT_EXISTS: "Đã có nhóm thử nghiệm mang nhãn này.",
    TELEMETRY_ALREADY_ENROLLED: "Người này đã thuộc một nhóm thử nghiệm.",
  },
  onTick: (ctx, now) => sweep(ctx, now),
  privacy: {
    exportFor,
    deleteFor,
    onConsentWithdrawn: (ctx, ws, user, purpose, at) => {
      if (purpose === PURPOSE) dropEvents(ctx, ws, user, at);
    },
  },
  revocations: {
    consent_withdrawn: (ctx, e) => e.purpose_id === PURPOSE && dropEvents(ctx, e.workspace_id as string, e.user_id as string, e.at) > 0,
    member_deleted: (ctx, e) => {
      const ws = e.workspace_id as string;
      const user = e.user_id as string;
      if (!enrollmentOf(ctx, ws, user)) return false;
      deleteFor(ctx, ws, user);
      return true;
    },
  },
};
