import LeNhipCore
import SwiftUI

/// Bản tóm tắt buổi sáng (G1‑H): giấc ngủ đêm qua và bước chân hôm qua. Mỗi dòng nói rõ có dữ liệu, thiếu dữ liệu, nguồn chưa sẵn
/// sàng hay chưa bật. Thiếu dữ liệu không bao giờ hiện thành 0. Không điểm sức khỏe, không suy luận bệnh.
/// Bố cục theo PA06: một thẻ, mỗi dòng có biểu tượng, chữ đậm và chữ phụ; nút cao ≥ 44 pt; hỗ trợ Dynamic Type và VoiceOver.
struct MorningBriefView: View {
    let store: BriefStore

    private static let vi = Locale(identifier: "vi_VN")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("brand").font(.largeTitle.bold()).foregroundStyle(Pa06.text)
                Divider().overlay(Pa06.border)
                Text("brief_title").font(.title.bold()).foregroundStyle(Pa06.text).accessibilityAddTraits(.isHeader)
                if let today = store.health?.today {
                    Text("brief_date \(dateLabel(today)) \(store.zone)").font(.subheadline).foregroundStyle(Pa06.muted)
                }
                content
            }
            .padding(20)
        }
        .background(Pa06.bg.ignoresSafeArea())
        .tint(Pa06.cta)
    }

    @ViewBuilder private var content: some View {
        if store.loading && store.health == nil {
            Text("brief_loading").foregroundStyle(Pa06.muted)
        } else if let h = store.health {
            VStack(alignment: .leading, spacing: 12) {
                row(icon: "moon.zzz", label: "brief_sleep_label", line: h.sleep, type: .SLEEP)
                Divider().overlay(Pa06.border)
                row(icon: "figure.walk", label: "brief_steps_label", line: h.steps, type: .STEPS)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(Pa06.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Pa06.border))

            if store.availability == .OS_UNSUPPORTED {
                Text("availability_os_unsupported").foregroundStyle(Pa06.muted)
            }
            if h.sourceNeedsConfirmation, let source = store.sourceId {
                Text("brief_source_confirm \(source)").font(.subheadline).foregroundStyle(Pa06.muted)
                Button { Task { await store.confirmSource(source) } } label: {
                    Text("brief_source_confirm_button").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
            if h.sleep.state == .MISSING || h.steps.state == .MISSING {
                Text("brief_missing_help").font(.subheadline).foregroundStyle(Pa06.muted)
            }
            Button { Task { await store.reload() } } label: {
                Text("brief_refresh").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            Text("brief_local_note").font(.footnote).foregroundStyle(Pa06.muted)
        }
    }

    private func row(icon: String, label: LocalizedStringKey, line: BriefLine, type: HealthType) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Trạng thái luôn có chữ; biểu tượng chỉ trang trí (V3.0.0 §3: «trạng thái chữ + biểu tượng»).
            Image(systemName: icon).foregroundStyle(Pa06.cta).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.subheadline).foregroundStyle(Pa06.muted)
                text(line, type)
                    .font(line.state == .DATA ? .title3.bold() : .body)
                    .foregroundStyle(line.state == .DATA ? Pa06.text : Pa06.muted)
                    .fixedSize(horizontal: false, vertical: true)
                switch line.state {
                case .OFF:
                    Button { Task { await store.enable(type) } } label: {
                        Text(type == .SLEEP ? "brief_sleep_enable" : "brief_steps_enable").bold().frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Pa06.bg)
                case .DATA, .MISSING:
                    Button { Task { await store.disable(type) } } label: {
                        Text(type == .SLEEP ? "brief_sleep_disable" : "brief_steps_disable").font(.footnote).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Pa06.muted)
                default:
                    EmptyView()
                }
            }
        }
    }

    private func text(_ line: BriefLine, _ type: HealthType) -> Text {
        switch (line.state, type) {
        case (.DATA, .SLEEP): return Text("brief_sleep \(duration(line.value ?? 0))")
        case (.DATA, .STEPS): return Text("brief_steps \((line.value ?? 0).formatted(.number.locale(Self.vi)))")
        case (.MISSING, .SLEEP): return Text("brief_sleep_missing")
        case (.MISSING, .STEPS): return Text("brief_steps_missing")
        case (.UNAVAILABLE, _): return Text("brief_unavailable")
        // iOS không có trạng thái thu hồi chắc chắn; mục bị tắt trong LeNhip hiện như chưa bật.
        case (.OFF, .SLEEP), (.REVOKED, .SLEEP): return Text("brief_sleep_off")
        case (.OFF, .STEPS), (.REVOKED, .STEPS): return Text("brief_steps_off")
        }
    }

    private func duration(_ seconds: Int64) -> String {
        let (h, m) = Brief.hoursMinutes(seconds)
        if h == 0 { return String(localized: "duration_m \(m)") }
        if m == 0 { return String(localized: "duration_h \(h)") }
        return String(localized: "duration_hm \(h) \(m)")
    }

    private func dateLabel(_ date: String) -> String {
        let p = date.split(separator: "-").compactMap { Int($0) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: store.zone) ?? .current
        guard p.count == 3, let d = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return date }
        let f = DateFormatter()
        f.locale = Self.vi
        f.timeZone = cal.timeZone
        f.dateFormat = "EEEE, d/M/yyyy"
        return f.string(from: d)
    }
}
