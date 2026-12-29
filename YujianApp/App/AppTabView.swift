import SwiftUI

struct AppTabView: View {
    @Binding var selectedTab: AppTab
    @State private var capture: CaptureRequest?

    @State private var transition:HomeTransfer?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab, capture: $capture, transition:$transition)
                .tabItem { Label("首页", systemImage: "house") }
                .tag(AppTab.home)

            RecognitionView(capture: $capture, selectedTab: $selectedTab)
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
        .overlay {
            if let transition,selectedTab == .recognition {
                TimelineView(.animation) { _ in
                    let elapsed=1000*(ProcessInfo.processInfo.systemUptime-transition.started)
                    if elapsed < 540 {
                        HomeScene(state:transition.snapshot(elapsed),media:transition.media,send:{_ in})
                            .accessibilityHidden(true)
                    }
                }
                .allowsHitTesting(false)
                .task(id:transition.started) {
                    try? await Task.sleep(for:.milliseconds(540))
                    if !Task.isCancelled,self.transition?.started==transition.started {self.transition=nil}
                }
            }
        }
        .onChange(of:phase) { _,next in if next != .active {transition=nil;capture=nil} }
        .onChange(of:selectedTab) { _,tab in if tab != .recognition {transition=nil;capture=nil} }
    }
}
