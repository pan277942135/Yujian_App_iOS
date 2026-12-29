import SwiftData
import SwiftUI

@main
@MainActor
struct YujianApp: App {
    @State private var selectedTab = AppTab.home

    private let modelContainer: ModelContainer?
    private let storageError: String?

    init() {
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-isolated-archive") {
                let store = ModelConfiguration(isStoredInMemoryOnly: true)
                modelContainer = try ModelContainer(for: SavedFishCatch.self, configurations: store)
            } else {
                modelContainer = try ModelContainer(for: SavedFishCatch.self)
            }
            #else
            modelContainer = try ModelContainer(for: SavedFishCatch.self)
            #endif
            storageError = nil
        } catch {
            modelContainer = nil
            storageError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer {
                AppTabView(selectedTab: $selectedTab)
                    .modelContainer(modelContainer)
            } else {
                StorageUnavailableView(details: storageError ?? "本地存储不可用。")
            }
        }
    }
}

enum AppTab: Hashable {
    case home
    case recognition
    case guide
    case catches
}

private struct StorageUnavailableView: View {
    let details: String

    var body: some View {
        ContentUnavailableView(
            "无法打开本地鱼获",
            systemImage: "externaldrive.badge.exclamationmark",
            description: Text(details)
        )
    }
}
