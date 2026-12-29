import os
import SwiftUI
import SwiftData
import Combine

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
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @AppStorage("yujian.account.username") private var account = ""
    @AppStorage("yujian.lastVerifiedCatch") private var verified = ""
    @State private var revision = 0
    @State private var archive = HomeArchive([])
    @State private var base = HomeState(load: .loading)
    @State private var loadedRevision = -1
    @State private var dates: [String: FormattedCapture] = [:]

    var body: some View {
        HomePresentation(selectedTab: $selectedTab, capture: $capture, transition: $transition,
                         rows: archive.rows, index: archive.index, base: base,
                         revision: loadedRevision, retry: { revision += 1 })
            .task(id: revision) {
                let token = revision
                do {
                    let next = try await HomeArchiveReader.shared.read(context.container)
                    guard !Task.isCancelled, revision == token else { return }
                    let updated = CatchMetrics.measure("HomeProjection") { snapshot(next, .shanghai, Date()) }
                    archive = next
                    base = updated
                    loadedRevision = token
                } catch {
                    if !Task.isCancelled && revision == token { base.load = .failed }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)
                .receive(on: DispatchQueue.main)) { _ in revision += 1 }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in revision += 1 }
            .onChange(of: verified) { _, id in if !id.isEmpty { revision += 1 } }
            .onChange(of: phase) { _, value in if value == .active { revision += 1 } }
            .onChange(of: account) { _, _ in
                base = HomeState(load: .loading)
                archive = HomeArchive([])
                dates = [:]
                revision += 1
            }
    }

    private struct FormattedCapture {
        let date: Date
        let currentYear: Bool
        let text: String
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
    private func snapshot(_ archive: HomeArchive, _ cal: Calendar, _ now: Date) -> HomeState {
        var updated = [String: FormattedCapture]()
        let cards = archive.rows.map { item in
            let current = cal.isDate(item.capturedAt, equalTo: now, toGranularity: .year)
            let date: FormattedCapture
            if let old = dates[item.id], old.date == item.capturedAt, old.currentYear == current {
                date = old
            } else {
                date = FormattedCapture(date: item.capturedAt, currentYear: current,
                    text: (current ? Self.shortDate : Self.longDate).string(from: item.capturedAt))
            }
            updated[item.id] = date
            return HomeRecord(id:item.id,name:item.speciesName,date:date.text,
                media:"photo:"+item.id,weight:item.weight.map { "重量  \($0.formatted()) kg" },
                length:item.length.map { "长度  \($0.formatted()) cm" })
        }
        dates = updated
        return HomeState(records:cards,species:archive.species,days:archive.days)
    }
}

private actor HomeArchiveReader {
    static let shared = HomeArchiveReader()
    func read(_ container: ModelContainer) throws -> HomeArchive {
        let context = ModelContext(container)
        var request = FetchDescriptor<SavedFishCatch>(sortBy: [
            SortDescriptor(\SavedFishCatch.capturedAt, order: .reverse), SortDescriptor(\SavedFishCatch.clientRecordID)
        ])
        request.propertiesToFetch = [\.clientRecordID, \.serverCatchID, \.capturedAt, \.speciesID,
            \.speciesKey, \.speciesName, \.imageFileName, \.imageSHA256, \.contourRevision,
            \.weightKilograms, \.lengthCentimeters]
        request.fetchLimit = 128
        var entries = [HomeEntry]()
        while true {
            try Task.checkCancellation()
            request.fetchOffset = entries.count
            let page = try context.fetch(request)
            for row in page {
                entries.append(HomeEntry(id: row.clientRecordID, server: row.serverCatchID,
                    capturedAt: row.capturedAt, speciesID: row.speciesID, speciesKey: row.speciesKey,
                    speciesName: row.speciesName, imageFileName: row.imageFileName, imageSHA256: row.imageSHA256,
                    contourRevision: row.contourRevision, weight: row.weightKilograms, length: row.lengthCentimeters))
            }
            if page.count < 128 { break }
        }
        return HomeArchive(entries)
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
    let rows: [HomeEntry]
    let index: HomeRowIndex
    let base: HomeState
    let revision: Int
    let retry: () -> Void
    @AppStorage("yujian.lastVerifiedCatch") private var verifiedID = ""
    @State private var missingTarget = false
    @AppStorage("yujian.account.username") private var account = ""
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.modelContext) private var context
    @State private var selected = ""
    @State private var lastOffset = 0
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
        lastOffset=index[id] ?? 0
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
        state.selectedOffset = index[selected] ?? 0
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
                return AnyView(NativePhoto(record:item,ticket:selected==item.id ? ready:nil))
            }
            return AnyView(NativeWater(key:key,state:s))
        }
        HomeScene(state:state,media:render) { action in
            cancel()
            switch action {
            case .interrupt: break
            case .retry: retry()
            case .select(let id): select(id)
            case .detail(let id): detail=try? SavedFishCatch.lookup(id, in: context)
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
                lastOffset = index[id] ?? 0
                verifiedID = ""
                return
            }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, verifiedID == id, base.load == .ready else { return }
            verifiedID = ""
            missingTarget = true
        }
        .alert("暂未定位到新鱼获，请在手账核对。", isPresented: $missingTarget) {
            Button("查看手账") { selectedTab = .catches }
            Button("关闭", role: .cancel) {}
        }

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
        .onChange(of:revision) { _,_ in
            cancel()
            if selectedTab == .home, let offset = index[verifiedID] {
                selected = verifiedID
                lastOffset = offset
                verifiedID = ""
            } else if let offset = index[selected] {
                lastOffset = offset
            } else {
                lastOffset = max(0, min(lastOffset, rows.count - 1))
                selected = rows.isEmpty ? "" : rows[lastOffset].id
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
                        NavigationLink(item.speciesName) { DayCatchDetail(id: item.id) }
                    }
                }.navigationTitle("按记录日浏览").toolbar {Button("返回"){days=false}}
            }
        }
        .alert("本机档案",isPresented:$profile) {
            Button("好") {}
        } message: {Text("此处展示设备本地记录。请在鱼获详情的同步入口登录。")}
    }
}

private struct DayCatchDetail: View {
    let id: String
    @Environment(\.modelContext) private var context
    @State private var row: SavedFishCatch?
    @State private var unavailable = false
    var body: some View {
        Group {
            if let row { CatchDetailView(record: row) }
            else if unavailable { Text("暂时无法读取该记录") }
            else { ProgressView() }
        }.task(id: id) {
            row = try? SavedFishCatch.lookup(id, in: context)
            unavailable = row == nil
        }
    }
}
