// Migration 0011 (V1.0.1, SRS V1.1 mục 25, 26 và SRS V2.0 mục 13; LNH-D08, LNH-D12; LNH-T70, LNH-T71): telemetry beta opt-in và cohort.
//   tel_cohorts  một cohort beta hoặc dogfood: nhãn kỹ thuật (không tên người), nhóm INTERNAL/EXTERNAL, analysis_zone (IANA)
//   tel_members  người được vận hành viên ghi vào một cohort: nền tảng chính (IOS/ANDROID/WEB), bí danh `subject` ngẫu nhiên,
//                thời điểm ghi danh. Một người một cohort trong một workspace.
//   tel_events   sự kiện tối thiểu theo allowlist, chỉ gắn với bí danh: tên, tính năng, kết quả, mã lỗi, thời lượng, nền tảng, build,
//                thời điểm (tới phút). Không giá trị sức khỏe, không nội dung, không văn bản tự do, không tên máy hay user agent.
// Không bảng nào ở đây nối với sổ tác vụ: telemetry tách khỏi sổ thực thi và audit (SRS V1.1 mục 21, 24).
// Chỉ dựa vào lược đồ tới hết 0005. Đã phát hành thì không sửa chuỗi sql; cần đổi thì thêm migration mới.
import type { Migration } from "../store.ts";

export const m0011: Migration = {
  id: "0011_telemetry",
  sha256: "19335574b8d648e8b63481d0f9f9a06c049167c2abe3af6dc91919f0c71e95f5",
  sql: `
CREATE TABLE tel_cohorts (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL,
  label TEXT NOT NULL,
  grp TEXT NOT NULL CHECK (grp IN ('INTERNAL','EXTERNAL')),
  analysis_zone TEXT NOT NULL,
  created_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE (workspace_id, label)
);
CREATE TABLE tel_members (
  workspace_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  cohort_id TEXT NOT NULL REFERENCES tel_cohorts(id),
  platform TEXT NOT NULL CHECK (platform IN ('IOS','ANDROID','WEB')),
  subject TEXT NOT NULL UNIQUE,
  enrolled_at TEXT NOT NULL,
  PRIMARY KEY (workspace_id, user_id)
);
CREATE INDEX tel_members_cohort ON tel_members(cohort_id);
CREATE TABLE tel_events (
  subject TEXT NOT NULL,
  event_id TEXT NOT NULL,
  name TEXT NOT NULL CHECK (name IN ('onboarding_completed','core_journey','session_end','error')),
  feature TEXT CHECK (feature IS NULL OR feature IN ('onboarding','brief','calendar','home','health','inbox','messages','settings')),
  outcome TEXT CHECK (outcome IS NULL OR outcome IN ('COMPLETED','MISSING_DATA','CLEAN','CRASH')),
  code TEXT,
  duration_ms INTEGER CHECK (duration_ms IS NULL OR (duration_ms >= 0 AND duration_ms <= 86400000)),
  platform TEXT NOT NULL CHECK (platform IN ('IOS','ANDROID','WEB')),
  build TEXT NOT NULL,
  at TEXT NOT NULL,
  received_at TEXT NOT NULL,
  PRIMARY KEY (subject, event_id)
);
CREATE INDEX tel_events_received ON tel_events(received_at);
`,
};
