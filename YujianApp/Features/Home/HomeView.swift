import os
import SwiftUI
import SwiftData

enum CaptureRequest:Equatable { case album, camera(TimeInterval) }
struct HomeTransfer {
    let started:TimeInterval
    let state:HomeState
    let media:HomeMedia
    func snapshot(_ elapsed:Double)->HomeState {
        var frame=state
        frame.wave=min(540,max(0,elapsed))
        return frame
    }
}

struct HomeView: View {
    @Binding var selectedTab: AppTab
    @Binding var capture: CaptureRequest?
    @Binding var transition:HomeTransfer?
    @Query(sort: [SortDescriptor(\SavedFishCatch.capturedAt, order: .reverse), SortDescriptor(\SavedFishCatch.clientRecordID)]) private var catches: [SavedFishCatch]
    private var entries: [SavedFishCatch] {
        var seen = Set<String>()
        return catches.filter { seen.insert($0.serverCatchID.map { "remote:"+$0 } ?? "local:"+$0.clientRecordID).inserted }
    }
    var body: some View {
        let rows = entries
        let cal = Calendar.shanghai
        let now = Date()
        let state = CatchMetrics.measure("HomeProjection") { snapshot(rows, cal, now) }
        let index = HomeRowIndex(ids: state.records.map(\.id), digests: rows.map(\.imageSHA256))
        HomePresentation(selectedTab: $selectedTab, capture: $capture, transition: $transition,
                         rows: rows, index: index, base: state, fetchFailed: _catches.fetchError != nil)
    }
    private static func makeFormatter(_ pattern: String) -> DateFormatter {
        let value = DateFormatter()
        value.locale = Locale(identifier:"zh_CN")
        value.timeZone = TimeZone(identifier:"Asia/Shanghai")
        value.dateFormat = pattern
        return value
    }
    private static let shortDate = makeFormatter("M月d日 HH:mm")
    private static let longDate = makeFormatter("yyyy年M月d日 HH:mm")
    private func snapshot(_ rows:[SavedFishCatch], _ cal: Calendar, _ now: Date) -> HomeState {
        let short = Self.shortDate
        let long = Self.longDate
        let cards = rows.map { item in
            let formatter = cal.isDate(item.capturedAt,equalTo:now,toGranularity:.year) ? short:long
            return HomeRecord(id:item.clientRecordID,name:item.speciesName,date:formatter.string(from:item.capturedAt),
                media:"photo:"+item.clientRecordID,weight:item.weightKilograms.map { "重量  \($0.formatted()) kg" },
                length:item.lengthCentimeters.map { "长度  \($0.formatted()) cm" })
        }
        let species = Set(rows.map { $0.speciesID ?? $0.speciesKey }.filter { !$0.isEmpty })
        let count = Set(rows.map { cal.startOfDay(for:$0.capturedAt) }).count
        return HomeState(records:cards,species:species.count,days:count)
    }
}

private extension Calendar {
    static var shanghai: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return value
    }
}

private struct HomePresentation: View {
    @Binding var selectedTab: AppTab
    @Binding var capture: CaptureRequest?
    @Binding var transition: HomeTransfer?
    let rows: [SavedFishCatch]
    let index: HomeRowIndex
    let base: HomeState
    let fetchFailed: Bool
    @AppStorage("yujian.lastVerifiedCatch") private var verifiedID = ""
    @State private var missingTarget = false
    @AppStorage("yujian.account.username") private var account = ""
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.modelContext) private var context
    @State private var load:ArchivePhase = .loading
    @State private var selected = ""
    private func confirm() {
        do {
            _ = try context.fetchCount(FetchDescriptor<SavedFishCatch>())
            load = .ready
        } catch {load = .failed}
    }
    @Environment(\.scenePhase) private var phase
    @ScaledMetric private var typeSize:CGFloat=17
    @State private var serial=0
    @State private var ready:Int?
    @State private var settling:Task<Void,Never>?
    private func cancel() {
        settling?.cancel()
        serial+=1
        ready=nil
    }
    private func select(_ id:String) {
        guard selected != id else {return}
        cancel()
        selected=id
        let token=serial
        settling=Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(455))
            guard !Task.isCancelled,serial==token,phase == .active,!reduce,selectedTab == .home,
                  detail==nil,selected==id,rows.count>1 else {return}
            ready=token
        }
    }
    @State private var detail: SavedFishCatch?
    @State private var profile = false
    @State private var days = false
    @State private var day = Date()

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        return c
    }
    private var presentation: HomeState {
        var state = base
        state.load = fetchFailed ? .failed : load
        state.selectedID = selected
        state.reduce = reduce
        state.fontScale = Double(typeSize / 17)
        return state
    }
    var body: some View {
        let state = presentation
        let render:HomeMedia={ key,s in
            if let offset = index.photoOffset(key) {
                let item = rows[offset]
                return AnyView(NativePhoto(record:item,ticket:selected==item.clientRecordID ? ready:nil))
            }
            return AnyView(NativeWater(key:key,state:s))
        }
        HomeScene(state:state,media:render) { action in
            cancel()
            switch action {
            case .interrupt: break
            case .retry: confirm()
            case .select(let id): select(id)
            case .detail(let id): detail=index[id].map { rows[$0] }
            case .archive: selectedTab = .catches
            case .guide: selectedTab = .guide
            case .camera:
                guard selectedTab == .home,capture==nil,transition==nil else {return}
                os_signpost(.event, log: CatchMetrics.log, name: "CameraAction")
                let now=ProcessInfo.processInfo.systemUptime
                if !reduce {transition=HomeTransfer(started:now,state:state,media:render)}
                capture = .camera(now)
                selectedTab = .recognition
            case .album: capture = .album; selectedTab = .recognition
            case .days: day=rows.first?.capturedAt ?? Date(); days=true
            case .profile: profile=true
            default: break
            }
        }
        .toolbar(.hidden,for:.tabBar)
        .task(id: selectedTab == .home ? verifiedID : "") {
            let id = verifiedID
            guard !id.isEmpty, selectedTab == .home else { return }
            if index[id] != nil {
                cancel()
                selected = id
                verifiedID = ""
                return
            }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, verifiedID == id else { return }
            verifiedID = ""
            missingTarget = true
        }
        .alert("暂未定位到新鱼获，请在手账核对。", isPresented: $missingTarget) {
            Button("查看手账") { selectedTab = .catches }
            Button("关闭", role: .cancel) {}
        }
        .onAppear {confirm()}
        .onDisappear {cancel()}
        .onChange(of:phase) { _,_ in cancel() }
        .onChange(of: account) { _, _ in
            cancel()
            verifiedID = ""
            detail = nil
            selected = ""
            Task { await HomeImageCache.shared.purge() }
        }
        .onChange(of:reduce) { _,_ in cancel() }
        .onChange(of:selectedTab) { _,_ in cancel() }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
            cancel()
            Task { await HomeImageCache.shared.purge() }
        }
        .onChange(of:index.digests) { _,_ in cancel() }
        .onChange(of:index.ids) { old,new in
            cancel()
            if selectedTab == .home, new.contains(verifiedID) {
                selected = verifiedID
                verifiedID = ""
            } else if !new.contains(selected) {
                let i = min(old.firstIndex(of:selected) ?? 0,new.count-1)
                selected = i<0 ? "" : new[i]
            }
        }
        .sheet(item:$detail) { item in
            NavigationStack {
                CatchDetailView(record:item).toolbar { ToolbarItem(placement:.cancellationAction) {Button("返回"){detail=nil}} }
            }
        }
        .sheet(isPresented:$days) {
            NavigationStack {
                List {
                    DatePicker("记录日",selection:$day,displayedComponents:.date).environment(\.timeZone,calendar.timeZone)
                    ForEach(rows.filter{calendar.isDate($0.capturedAt,inSameDayAs:day)}) { item in
                        NavigationLink(item.speciesName) { CatchDetailView(record:item) }
                    }
                }.navigationTitle("按记录日浏览").toolbar {Button("返回"){days=false}}
            }
        }
        .alert("本机档案",isPresented:$profile) {
            Button("好") {}
        } message: {Text("此处展示设备本地记录。请在鱼获详情的同步入口登录。")}
    }
}
