import SwiftUI
import Combine

@MainActor
struct PINView: View {
    @ObservedObject var access: Access
    @ObservedObject var brand: Brand
    @State private var digits = ""
    @State private var first: String?
    @State private var mismatch = false
    @State private var now = Date()
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "delete"]
    private var locked: Int { access.throttle.secondsRemaining(at: now) }

    private var title: String {
        if first != nil { return "تأكيد الرقم السري" }
        switch access.screen {
        case .create: return "أنشئ رقم الإدارة السري"
        case .change: return "اختر رقمًا سريًا جديدًا"
        default: return "دخول الإدارة"
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 16) {
                    RestaurantMark(logo: brand.logo, size: 92)
                    Text(title).font(.largeTitle.bold()).multilineTextAlignment(.center)
                    Text(first != nil ? "أعد إدخال الأرقام الستة" : "أدخل ستة أرقام")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 18) {
                        ForEach(0..<6, id: \.self) { index in
                            Circle().fill(digits.count > index ? Palette.amber : Color.white.opacity(0.22))
                                .frame(width: 15, height: 15)
                        }
                    }
                    .padding(.top, 8)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("تم إدخال \(digits.count) من 6 أرقام")
                    Group {
                        if locked > 0 {
                            Text("حاول مجددًا بعد \(locked) ثانية")
                        } else if access.busy {
                            ProgressView()
                        } else {
                            Text(mismatch ? "الرقمان غير متطابقين، ابدأ من جديد" : access.message)
                        }
                    }
                    .font(.callout).foregroundColor(Palette.amber).frame(minHeight: 26)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(keys, id: \.self) { key in
                            if key.isEmpty { Color.clear.frame(height: 60) }
                            else {
                                Button { enter(key) } label: {
                                    Group {
                                        if key == "delete" { Image(systemName: "delete.left") }
                                        else { Text(key).monospacedDigit() }
                                    }
                                    .font(.system(size: 26, weight: .medium, design: .rounded))
                                    .frame(maxWidth: .infinity, minHeight: 60)
                                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 16))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(key == "delete" ? "حذف رقم" : key)
                            }
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: 338)
                    .disabled(access.busy || locked > 0)
                    if access.screen == .create {
                        Text("احتفظ بالرقم في مكان آمن لاستخدامه في إدارة المنيو.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Button("إلغاء") { access.cancel() }
                            .frame(minHeight: 44).disabled(access.busy)
                    }
                }
                .foregroundColor(Palette.cream)
                .padding(.horizontal, 24).padding(.vertical, 28)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now = $0 }
        .task(id: access.screen) {
            // Return to the menu if a visitor happens to discover the gesture.
            if access.screen == .unlock {
                try? await Task.sleep(nanoseconds: 90_000_000_000)
                if !Task.isCancelled && access.screen == .unlock { access.cancel() }
            }
        }
    }

    private func enter(_ key: String) {
        if key == "delete" {
            if !digits.isEmpty { digits.removeLast() }
            return
        }
        mismatch = false
        digits.append(contentsOf: key)
        guard digits.count == 6 else { return }
        let attempt = digits
        digits = ""
        if access.screen != .unlock {
            guard let original = first else { first = attempt; return }
            first = nil
            guard attempt == original else { mismatch = true; return }
        }
        access.submit(attempt)
    }
}
