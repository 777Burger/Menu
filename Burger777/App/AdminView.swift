import SwiftUI
import UIKit
import Combine
import PhotosUI

@MainActor
struct AdminView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var brand: Brand
    @ObservedObject var access: Access
    @State private var draft: Burger777Configuration
    @StateObject private var address: MenuAddressInput
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var errorText = ""
    @State private var guided = UIAccessibility.isGuidedAccessEnabled
    private let intervals = [0, 1, 5, 10, 15, 30, 60, 120, 360, 720, 1440]

    init(browser: Browser, brand: Brand, access: Access) {
        self.browser = browser
        self.brand = brand
        self.access = access
        _draft = State(initialValue: browser.settings)
        _address = StateObject(wrappedValue: MenuAddressInput(url: browser.settings.home))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                RestaurantMark(logo: brand.logo, size: 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text("لوحة الإدارة").font(.title.bold())
                    Text("Burger777").font(.subheadline.weight(.semibold))
                        .foregroundColor(Palette.amber)
                        .environment(\.layoutDirection, .leftToRight)
                }
                Spacer()
                Button("إلغاء") {
                    address.finish()
                    access.cancel()
                }.disabled(importing)
                Button("حفظ وخروج") { saveAndExit() }
                    .buttonStyle(.borderedProminent)
                    .foregroundColor(Palette.background)
                    .disabled(importing)
            }
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    website
                    scrolling
                    identity
                    security
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.guidedAccessStatusDidChangeNotification)) { _ in
            guided = UIAccessibility.isGuidedAccessEnabled
        }
        .alert("تعذّر إتمام العملية", isPresented: Binding(
            get: { !errorText.isEmpty }, set: { if !$0 { errorText = "" } }
        )) {
            Button("حسنًا") { errorText = "" }
        } message: { Text(errorText) }
    }

    private var website: some View {
        panel("الموقع والمزامنة", symbol: "globe") {
            MenuAddressField(input: address)
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, minHeight: 52)
                .padding(.horizontal, 14)
                .background(Palette.background, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(address.focused ? Palette.amber : Color.clear, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            HStack(spacing: 16) {
                Button { address.selectAddress() } label: {
                    Label("تحرير الرابط", systemImage: "pencil")
                }
                .keyboardShortcut("l", modifiers: .command)
                PasteButton(payloadType: String.self) { strings in
                    if let value = strings.first { address.replace(with: value) }
                }
                .accessibilityLabel("لصق رابط المنيو")
                Spacer()
                Button("استعادة رابط المطعم") {
                    address.replace(with: MenuAddress.original.absoluteString)
                }
            }
            .font(.callout)
            .frame(minHeight: 44)
            if MenuAddress.parse(address.text) == nil {
                Text("أدخل رابط HTTPS صالحًا").font(.callout).foregroundColor(Palette.amber)
            }
            Divider()
            HStack {
                Text("التحديث التلقائي")
                Spacer()
                Picker("فترة التحديث", selection: $draft.refreshMinutes) {
                    ForEach(intervals, id: \.self) { minutes in
                        Text(intervalLabel(minutes)).tag(minutes)
                    }
                }
                .labelsHidden().pickerStyle(.menu)
            }
            HStack(spacing: 14) {
                if browser.syncing { ProgressView() }
                else {
                    Circle().fill(browser.schedule.retryAt != nil || !browser.online ? Palette.amber : Color.green)
                        .frame(width: 10, height: 10)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(syncStatus).font(.headline)
                    if let date = browser.schedule.lastSuccess {
                        Text("آخر مزامنة ناجحة \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button { syncNow() } label: {
                    Label("Sync Now", systemImage: "arrow.clockwise")
                        .environment(\.layoutDirection, .leftToRight)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .disabled(browser.syncing)
            }
            Text("تطبّق المزامنة الرابط المكتوب فورًا وتتجاوز ذاكرة التخزين المؤقت.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var scrolling: some View {
        panel("حركة المنيو", symbol: "arrow.up.and.down") {
            Toggle("التمرير التلقائي", isOn: $draft.autoScroll)
            HStack {
                Text("سرعة التمرير")
                Spacer()
                Text("\(draft.pointsPerSecond) نقطة في الثانية").monospacedDigit().foregroundColor(Palette.amber)
            }
            Slider(value: Binding(
                get: { Double(draft.pointsPerSecond) },
                set: { draft.pointsPerSecond = Int($0) }
            ), in: 5...150, step: 5)
            .disabled(!draft.autoScroll)
            .accessibilityLabel("سرعة التمرير")
            Divider()
            Stepper(value: $draft.idleSeconds, in: 5...600, step: 5) {
                Text("العودة للأعلى بعد \(draft.idleSeconds) ثانية من الخمول")
                    .monospacedDigit()
            }
            Text("تعمل العودة للأعلى بعد اللمس حتى عند إيقاف التمرير التلقائي.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var identity: some View {
        panel("شعار المطعم", symbol: "photo") {
            HStack(spacing: 18) {
                RestaurantMark(logo: brand.logo, size: 78)
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("اختيار صورة", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.bordered)
                .onChange(of: photo) { value in
                    guard let value else { return }
                    importPhoto(value)
                }
                if importing { ProgressView() }
                Spacer()
                if brand.logo != nil {
                    Button("استعادة الأصلي") {
                        do { try brand.restore() }
                        catch { errorText = "تعذّر استعادة الشعار الأصلي." }
                    }
                }
            }
            .disabled(importing)
            Toggle("إظهار الشعار أسفل المنيو", isOn: $draft.showLogo)
            Text("تُحفظ الصورة فورًا على هذا الجهاز وتظهر أثناء التحميل وفي لوحة الإدارة.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var security: some View {
        panel("حماية الجهاز", symbol: "lock.shield") {
            HStack {
                Text(guided ? "الوصول الموجّه مفعّل" : "الوصول الموجّه غير مفعّل")
                Spacer()
                Button("تغيير الرقم السري") {
                    address.finish()
                    access.requestChange()
                }.buttonStyle(.bordered).disabled(importing)
            }
            Text("للدخول مجددًا، انقر خمس مرات بسرعة أعلى يمين المنيو. استخدم الوصول الموجّه لمنع مغادرة التطبيق.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func panel<Content: View>(_ title: String, symbol: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(title, systemImage: symbol)
                .font(.title3.bold()).foregroundColor(Palette.cream)
            content()
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var syncStatus: String {
        if browser.syncing { return "جارٍ تحديث المنيو…" }
        if !browser.online { return "لا يوجد اتصال بالإنترنت" }
        if browser.schedule.retryAt != nil { return "تعذّر التحديث، ستتم إعادة المحاولة" }
        return browser.hasMenu ? "المنيو جاهز" : "بانتظار التحميل"
    }

    private func intervalLabel(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "إيقاف"
        case 1: return "كل دقيقة"
        case 5, 10: return "كل \(minutes) دقائق"
        case 60: return "كل ساعة"
        case 120: return "كل ساعتين"
        case 360: return "كل 6 ساعات"
        case 720: return "كل 12 ساعة"
        case 1440: return "كل يوم"
        default: return "كل \(minutes) دقيقة"
        }
    }

    private func saveAndExit() {
        guard let home = validAddress() else { return }
        draft.home = home
        do {
            try browser.apply(draft)
            access.cancel()
        } catch {
            errorText = "تعذّر حفظ الإعدادات."
        }
    }

    private func syncNow() {
        guard let home = validAddress() else { return }
        if home == browser.settings.home {
            browser.sync()
        } else {
            var updated = browser.settings
            updated.home = home
            do { try browser.apply(updated) }
            catch { errorText = "تعذّر حفظ الرابط." }
        }
    }

    private func validAddress() -> URL? {
        address.finish()
        let url = MenuAddress.parse(address.text)
        if url == nil {
            errorText = "استخدم رابطًا يبدأ بـ https:// من دون مسافات أو بيانات دخول."
        }
        return url
    }

    private func importPhoto(_ selection: PhotosPickerItem) {
        importing = true
        Task {
            defer { importing = false; photo = nil }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try await brand.replace(with: data)
            } catch {
                errorText = "تعذّر قراءة الصورة أو حفظها. اختر صورة أخرى."
            }
        }
    }
}
