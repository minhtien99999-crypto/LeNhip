import SwiftUI

/// Bảng màu PA06 Cyan Đêm (đặc tả V3.0.0 §3, tài liệu tham khảo): nền, thẻ, viền, CTA, chữ, chữ phụ.
enum Pa06 {
    static let bg = Color(hex: 0x0A202B)
    static let card = Color(hex: 0x112F3C)
    static let border = Color(hex: 0x2B505E)
    static let cta = Color(hex: 0x68E7EB)
    static let text = Color(hex: 0xEDF8FA)
    static let muted = Color(hex: 0xB4CBD3)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
