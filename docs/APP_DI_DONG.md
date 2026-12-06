# App iOS và Android cho beta (bản đầu, LNH-D01, LNH-D02)

Ngày 06/12/2026. Bản dựng đầu của hai app native cho đầu ra bắt buộc của beta (SRS V2.0 §01 **G1‑H**): Bản tóm tắt buổi sáng với
giấc ngủ và bước chân, dựng hoàn toàn trên điện thoại. Tài liệu này không định nghĩa mã LNH mới; nó ghi phần đã làm cho LNH-D01 và
LNH-D02 (`docs/RA_SOAT_LENHIP_V1_1.md`), phần chưa làm và các giả định cần người quyết.

## 1. Có gì

| Phần | iOS (`ios/`) | Android (`android/`) |
|---|---|---|
| Lõi thuần, không phụ thuộc OS | Swift package `ios/LeNhipCore` | Build Kotlin/JVM `android/core` |
| LNH-SLEEP-1 | `Sleep.swift`, port từng dòng của `web/shared/sleep.js` | `Sleep.kt`, cùng cách port |
| Múi giờ, RFC 3339 | `Zone.swift` (tzdata của OS) | `Zone.kt` (`java.time`) |
| JCS RFC 8785 + SHA-256 base64url | `Jcs.swift` (CryptoKit; bản thuần Swift khi chạy kiểm thử trên Linux) | `Jcs.kt` |
| Trạng thái dòng của bản tóm tắt | `Brief.swift` | `Brief.kt` |
| Hợp đồng HealthSource | `HealthSource.swift` (giao thức) + `ios/LeNhip/HealthKitSource.swift` | `HealthSource.kt` (interface) + `app/.../HealthConnectSource.kt` |
| Màn hình | SwiftUI `MorningBriefView.swift` | Compose `MorningBriefScreen.kt`, màn giải thích quyền của Health Connect |
| Kiểm thử | `swift test`: S01–S16, 6 vector JCS, số ECMAScript, trạng thái dòng | `./gradlew -p core test`: cùng bộ |

Fixture không chép sang hai app: kiểm thử đọc thẳng `contracts/fixtures/` ở gốc repo, so **toàn bộ** kết quả (không chỉ phép kiểm
viết tay) với trường `expected` của từng ca, như `tests/sleep.test.ts`.

### Bản tóm tắt buổi sáng

- Hai dòng: giấc ngủ đêm qua (episode chính kết thúc trong ngày hôm nay theo `analysis_zone`) và bước chân hôm qua.
- Mỗi dòng một trong năm trạng thái: có dữ liệu, thiếu dữ liệu, nguồn chưa sẵn sàng, quyền đang tắt, chưa bật. Thiếu không bao giờ
  hiện thành 0; 0 chỉ hiện khi có quan sát hợp lệ (aggregate của nền tảng).
- Quyền xin **từng mục**, chỉ khi người dùng bấm bật mục đó, ở foreground (V2.0 §03). Không đọc nền, không ghi, không xin lịch sử dài.
- iOS không cho biết quyền đọc bị từ chối hay chưa có số liệu: dòng hiện «thiếu» trung tính và gợi ý kiểm quyền trong ứng dụng Sức
  khỏe. Android đọc được quyền đã cấp nên phân biệt «quyền đang tắt» và mở cài đặt Health Connect.
- Android kiểm hồ sơ công việc (`PROFILE_UNSUPPORTED`) và Health Connect cần cập nhật (`UPDATE_REQUIRED`).
- Nguồn ngủ tự chọn (dữ liệu mới nhất) hiện câu xin xác nhận và nút «Dùng nguồn này» (LNH-SLEEP-1 bước 1).
- Không mạng: app Android không khai `INTERNET`; app iOS không gọi mạng. Số liệu chỉ ở bộ nhớ tiến trình. Bộ nhớ của app chỉ giữ lựa
  chọn bật mục, nguồn đã xác nhận, `analysis_zone`, số `source_revision` và một chuỗi băm của bản ghi; Android tắt sao lưu đám mây.
- `source_revision` tăng khi tập bản ghi đọc được đổi (thêm, sửa, xóa) hoặc đổi nguồn chọn, theo dấu vân tay JCS + SHA-256.
- Giao diện theo bảng màu PA06 Cyan Đêm của gói Design Input V3.0.0 (tài liệu tham khảo do Minh gửi, không nằm trong repo): nền
  `#0A202B`, thẻ `#112F3C`, viền `#2B505E`, CTA `#68E7EB`, chữ `#EDF8FA`, chữ phụ `#B4CBD3`; nút cao ≥ 44 pt / 48 dp; biểu tượng ẩn
  với VoiceOver/TalkBack, trạng thái luôn có chữ.

## 2. Đã kiểm ở đâu

| Phép kiểm | Kết quả | Môi trường |
|---|---|---|
| Kotlin: S01–S16 (toàn bộ kết quả), 6 vector JCS, số ES, đầu vào sai, trạng thái dòng, revision | 8/8 qua | JDK 21, Gradle 8.14.3, Kotlin 2.0.21, Linux |
| Swift: cùng bộ | 8/8 qua | Swift 6.0.3 (ảnh Docker `swift:6.0-noble`), Linux, nhánh SHA-256 thuần Swift |
| Phép thử đột biến: đổi khoảng gom episode 90 → 91 phút | Cả hai bản báo S16 khác fixture | như trên |
| Cú pháp các tệp SwiftUI/HealthKit | `swiftc -parse` qua | Linux, **chưa biên dịch** |
| Khóa chuỗi giao diện | mọi khóa dùng trong mã đều có trong `Localizable.strings` / `strings.xml` | script kiểm tại chỗ |

**Chưa kiểm:** chưa biên dịch app iOS (cần Xcode 16 trên macOS) và app Android (máy dựng không tới được kho Maven của Google, nên
không tải được Android Gradle Plugin, Compose, Health Connect). Chưa chạy trên máy thật, chưa có HealthKit/Health Connect thật,
chưa kiểm VoiceOver/TalkBack, chưa chạy nhánh CryptoKit của `Jcs.swift`. Ca T01 (available, thu hồi quyền, lịch sử giới hạn,
personal/work profile, null so với 0, foreground, offline) **chưa chạy trên đích**.

## 3. Cách chạy

```bash
# Lõi iOS (macOS có Xcode 16, hoặc Linux có Swift 6)
cd ios/LeNhipCore && swift test
# Lõi Android (JDK 17+)
cd android && ./gradlew -p core test
# App iOS: cần XcodeGen
cd ios && xcodegen generate && open LeNhip.xcodeproj
# App Android: mở thư mục android/ bằng Android Studio, hoặc
cd android && ./gradlew :app:assembleDebug
```

## 4. Giả định cần quyết

| # | Giả định trong bản này | Ai quyết |
|---|---|---|
| A1 | Mã ứng dụng `vn.ledb.lenhip` (cả hai nền tảng) và tên hiển thị «LeNhịp». | LeDB, trước khi đăng ký App Store Connect / Play Console |
| A2 | iOS 18+, Android 14+ (minSdk 34), compileSdk/targetSdk 36, AGP 8.13.0, Kotlin 2.0.21, Compose BOM 2025.08.00, Health Connect client 1.1.0 (bản ổn định 08/10/2025). Phiên bản AGP và Compose chưa dựng thử. | Mobile engineer, khi mở trong Android Studio |
| A3 | Hai app riêng (SwiftUI, Compose), lõi viết hai lần và khóa bằng fixture chung, thay vì Kotlin Multiplatform. Theo SRS V1.1 §04 «giữ adapter OS riêng». | G0 |
| A4 | Bước chân hôm qua lấy theo lát ngày của `analysis_zone` trên iOS; trên Android lát ngày theo giờ local của Health Connect (múi của bản ghi), có thể lệch khi `analysis_zone` khác múi thiết bị. | Mobile engineer + LNH-SLEEP-1 owner |
| A5 | Chưa có cache 30 ngày: mỗi lần mở app đọc lại cửa sổ 8 ngày. `refreshAndInvalidate()` chỉ quên dấu vân tay. | Đủ cho beta nếu thời gian đọc chấp nhận được trên máy thật |
| A6 | Chưa có `exportLocalData()` có xác thực và màn xóa cache; hàm trả và xóa đúng phần dữ liệu riêng của app nhưng chưa có giao diện. | Trước G1‑H |
| A7 | Bản tóm tắt beta chỉ có giấc ngủ và bước chân. Lịch (G1‑C, tùy chọn), tin nhắn, bản nháp, đăng nhập và đồng bộ với máy chủ chưa có trong app. | Chủ sản phẩm |
| A8 | Câu chữ mới (đánh dấu «mới» trong tệp chuỗi) chưa qua người viết nội dung; màu hổ phách của LeLe (Android `Pa06.amber`) lấy gần đúng từ ảnh mẫu, chưa có mã gốc. Icon ứng dụng chưa gắn (gói icon ở `docs/source/`). | Thiết kế |
| A9 | Telemetry D7/D28 (V2.0 KPI) chưa có. | Chủ sản phẩm + CLO |

## 5. Việc tiếp theo

1. Mở hai project trên máy có Xcode 16 và Android Studio, sửa lỗi biên dịch nếu có, chạy trên một iPhone và một máy Android 14.
2. Chạy T01 trên đích; ghi biên bản.
3. Thêm icon từ gói nhận diện, màn chọn và đổi `analysis_zone`, màn xuất/xóa dữ liệu riêng có xác thực.
4. CI chạy `swift test` (macOS runner) và `./gradlew -p core test` để hai bản port không lệch khỏi fixture.
