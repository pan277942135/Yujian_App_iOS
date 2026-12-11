import SwiftUI

struct AppTabView: View {
    @Binding var selectedTab: AppTab

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem { Label("首页", systemImage: "house") }
                .tag(AppTab.home)

            RecognitionView()
                .tabItem { Label("识鱼", systemImage: "camera") }
                .tag(AppTab.recognition)

            FishGuideView()
                .tabItem { Label("鱼鉴", systemImage: "fish") }
                .tag(AppTab.guide)

            CatchArchiveView()
                .tabItem { Label("鱼获", systemImage: "book.closed") }
                .tag(AppTab.catches)
        }
        .tint(AppPalette.deepLake)
    }
}
