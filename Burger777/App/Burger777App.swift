import SwiftUI

@main
@MainActor
struct Burger777App: App {
    var body: some Scene {
        WindowGroup {
            Burger777Root()
                .preferredColorScheme(.dark)
                .tint(Palette.amber)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

@MainActor
private struct Burger777Root: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var access = Access()
    @StateObject private var browser = Browser()
    @StateObject private var brand = Brand()

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            MenuSurface(browser: browser)
                .ignoresSafeArea()
                .allowsHitTesting(access.screen == .customer)
                .accessibilityHidden(access.screen != .customer)
            if access.screen == .customer {
                if !browser.hasMenu {
                    LoadingView(browser: browser, brand: brand)
                } else if browser.settings.showLogo {
                    RestaurantMark(logo: brand.logo, size: 76)
                        .background(Palette.background.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.24), radius: 9, y: 3)
                        .padding(22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .allowsHitTesting(false)
                }
            }
            if access.screen == .admin || access.screen == .change {
                AdminView(browser: browser, brand: brand, access: access)
                    .environment(\.layoutDirection, .rightToLeft)
                    .allowsHitTesting(access.screen == .admin)
                    .accessibilityHidden(access.screen == .change)
            }
            if [.unlock, .change, .create].contains(access.screen) {
                PINView(access: access, brand: brand)
                    .id(access.screen)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            if access.screen == .unavailable || access.screen == .starting {
                Palette.background.ignoresSafeArea()
                if access.screen == .unavailable {
                    VStack(spacing: 22) {
                        Image(systemName: "lock.trianglebadge.exclamationmark").font(.largeTitle)
                        Text("تعذّر فتح بيانات الدخول. افتح قفل الجهاز وأعد المحاولة.")
                        Button("إعادة المحاولة") { access.start() }.buttonStyle(.bordered)
                    }
                }
            }
            if phase != .active {
                Palette.background.ignoresSafeArea()
                RestaurantMark(logo: brand.logo, size: 118)
            }
        }
        .onAppear {
            browser.unlock = { [weak access] in access?.requestUnlock() }
            if phase == .active { access.start() }
            updatePresentation()
        }
        .onChange(of: access.screen) { _ in updatePresentation() }
        .onChange(of: phase) { value in
            if value == .background { access.lock() }
            if value == .active { access.start() }
            updatePresentation()
        }
    }

    private func updatePresentation() {
        let ready = ![.create, .starting, .unavailable].contains(access.screen)
        browser.setPresentation(active: phase == .active && ready, customer: access.screen == .customer)
    }
}

private struct LoadingView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var brand: Brand

    var body: some View {
        ZStack {
            // Leave the corner gesture available even before the first successful load.
            Palette.background.ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 22) {
                RestaurantMark(logo: brand.logo, size: 146)
                if browser.schedule.retryAt == nil || browser.syncing {
                    ProgressView().controlSize(.large)
                    Text("جارٍ تحميل المنيو…").foregroundStyle(.secondary)
                } else {
                    Text(browser.online ? "تعذّر تحميل المنيو" : "لا يوجد اتصال بالإنترنت")
                        .font(.title2.bold())
                    Text("ستتم إعادة المحاولة تلقائيًا").foregroundStyle(.secondary)
                    Button("إعادة المحاولة الآن") { browser.sync() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .foregroundColor(Palette.background)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
