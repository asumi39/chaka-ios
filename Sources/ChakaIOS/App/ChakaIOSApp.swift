import ChakaIOSKit
import SwiftUI

@main
struct ChakaIOSApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var showAddTailnet = false

    var body: some Scene {
        WindowGroup {
            Group {
                switch store.phase {
                case .loading:
                    BootstrapView(
                        l10n: store.l10n,
                        isFailed: false,
                        errorMessage: nil,
                        onRetry: { store.start(force: true) }
                    )
                case .failed(let message):
                    BootstrapView(
                        l10n: store.l10n,
                        isFailed: true,
                        errorMessage: message,
                        onRetry: { store.start(force: true) }
                    )
                case .ready:
                    if store.isBound {
                        DashboardView(
                            store: store,
                            onOpenSettings: { showSettings = true },
                            onOpenAddTailnet: { showAddTailnet = true }
                        )
                    } else {
                        SignInView(
                            store: store,
                            onOpenSettings: { showSettings = true }
                        )
                    }
                }
            }
            .preferredColorScheme(.dark)
            .onAppear {
                store.start()
            }
            .onOpenURL { url in
                store.handleOpenURL(url)
            }
            .onChange(of: scenePhase) { newPhase in
                store.setSceneActive(newPhase == .active)
                if newPhase == .active {
                    Task { await store.refreshStateFromCore() }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheetView(
                    store: store,
                    onOpenAddTailnet: { showAddTailnet = true }
                )
            }
            .sheet(isPresented: $showAddTailnet) {
                AddTailnetSheetView(store: store)
            }
            .sheet(
                item: Binding(
                    get: { store.activeAnnouncement },
                    set: { next in
                        if next == nil, let current = store.activeAnnouncement {
                            store.dismissAnnouncement(current)
                        }
                    }
                )
            ) { ann in
                AnnouncementSheetView(
                    announcement: ann,
                    appVersion: store.appVersion,
                    locale: store.locale,
                    l10n: store.l10n,
                    onDeepLink: { url in store.handleOpenURL(url) },
                    onDismiss: { store.dismissAnnouncement(ann) }
                )
            }
        }
    }
}
