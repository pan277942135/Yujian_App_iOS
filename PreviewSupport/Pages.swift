import SwiftUI
struct SavedFishCatch: Identifiable {
 let speciesName:String, speciesKey:String, capturedAt:String, location:String?, story:String?
 var id:String { speciesKey }
 let serverCatchID:String? = nil, speciesID:String? = nil, entrySource="manual"
}
let examples = [
 SavedFishCatch(speciesName:"青鱼",speciesKey:"black_carp",capturedAt:"6月8日  06:40",location:"北岸",story:"清晨的芦苇边，水面刚起涟漪。"),
 SavedFishCatch(speciesName:"鳜鱼",speciesKey:"mandarin_fish",capturedAt:"5月2日  17:22",location:"长堤",story:"日落前，在长堤旁收竿。")]
struct CatchArchiveView: View {
 let filteredCatches = examples
 var body: some View {
 NavigationStack {
 VStack {
 Text("预览样例 · 仅展示手动记录").foregroundColor(AppPalette.mistBlueGray)
                    List(filteredCatches) { record in
                        NavigationLink {
                            CatchDetailView(record: record)
                        } label: {
                            CatchArchiveRow(record: record)
                        }
                        .listRowBackground(AppPalette.lakeWhite)

 }
 }
 .navigationTitle("我的鱼获")
 }
 }
}
private struct CatchArchiveRow: View {
    let record: SavedFishCatch

    var body: some View {
        HStack(spacing: 14) {
 Image(systemName:"fish.fill").font(.title2).foregroundStyle(AppPalette.deepLake).background(AppPalette.lakeWhite)
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 5) {
                Text(record.speciesName)
                    .font(.headline)
                    .foregroundStyle(AppPalette.deepLake)
                Text(record.capturedAt)
                    .font(.caption)
                    .foregroundStyle(AppPalette.mistBlueGray)
                Text(record.serverCatchID != nil
                     ? "已同步到服务端"
                     : (record.entrySource == "recognition_candidate" ? "本机模型识别" : "本机手动记录"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(record.serverCatchID == nil ? AppPalette.warmGold : AppPalette.deepLake)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
    }
}
struct CatchDetailView: View {
    let record: SavedFishCatch
    @State private var showRemoteSync = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
 Text("预览样例").foregroundColor(AppPalette.warmGold)
                VStack(alignment: .leading, spacing: 8) {
                    Text(record.speciesName)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(AppPalette.deepLake)
                    Text(record.speciesID.map { "服务端鱼种 ID · \($0)" } ?? "本地鱼种目录 · \(record.speciesKey)")
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.mistBlueGray)
                    if let serverCatchID = record.serverCatchID {
                        Text("服务端鱼获 ID · \(serverCatchID)")
                            .font(.caption.monospaced())
                            .foregroundStyle(AppPalette.deepLake)
                    }
                    Text(record.entrySource == "recognition_candidate"
                         ? "设备端模型识别 · 候选验证中"
                         : "手动记录")
                        .font(.caption)
                        .foregroundStyle(record.entrySource == "recognition_candidate" ? AppPalette.deepLake : AppPalette.warmGold)
                        .accessibilityIdentifier("catch-entry-source")
                    Text(record.capturedAt)
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.mistBlueGray)
                }

                if let location = record.location {
                    detailRow("地点", value: location)
                }
                if let story = record.story {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("钓获故事")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppPalette.mistBlueGray)
                        Text(story)
                            .font(.body)
                            .foregroundStyle(AppPalette.deepLake)
                    }
                }
            }
            .padding(20)
        }
        .background(AppPalette.lakeWhite)
        .navigationTitle("鱼获详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(AppPalette.mistBlueGray)
            Spacer()
            Text(value)
                .foregroundStyle(AppPalette.deepLake)
        }
        .font(.body)
    }
}

struct FishGuideSpecies: Identifiable {
 let id:String, name:String
 var speciesKey:String? {id}
 let category = "离线模型目录", summary = "仅显示工程内置类别，未连接在线鱼种资料。"
}
struct FishGuideView: View {
 let filteredSpecies = [
FishGuideSpecies(id:"bighead_carp",name:"鳙鱼"),
FishGuideSpecies(id:"black_carp",name:"青鱼"),
FishGuideSpecies(id:"blunt_snout_bream",name:"鳊鱼 / 武昌鱼"),
FishGuideSpecies(id:"chinese_catfish",name:"鲶鱼"),
FishGuideSpecies(id:"common_carp",name:"鲤鱼"),
FishGuideSpecies(id:"crucian_carp",name:"鲫鱼"),
FishGuideSpecies(id:"grass_carp",name:"草鱼"),
FishGuideSpecies(id:"largemouth_bass",name:"加州鲈"),
FishGuideSpecies(id:"mandarin_fish",name:"鳜鱼"),
FishGuideSpecies(id:"sharpbelly",name:"白条"),
FishGuideSpecies(id:"silver_carp",name:"白鲢"),
FishGuideSpecies(id:"snakehead",name:"黑鱼"),
FishGuideSpecies(id:"tilapia",name:"罗非鱼"),
FishGuideSpecies(id:"topmouth_culter",name:"翘嘴鲌"),
FishGuideSpecies(id:"yellow_catfish",name:"黄骨鱼"),
]
 var body: some View {
 NavigationStack {
 List {
                        ForEach(filteredSpecies) { fish in
                            NavigationLink {
                                FishSpeciesDetailView(species: fish)
                            } label: {
                                FishSpeciesRow(species: fish)
                            }
                            .listRowBackground(AppPalette.lakeWhite)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(AppPalette.lakeWhite)
            .navigationTitle("鱼种目录")
            .navigationBarTitleDisplayMode(.inline)
 }
 }
}
private struct FishSpeciesRow: View {
    let species: FishGuideSpecies

    var body: some View {
        HStack(spacing: 14) {
                Image(systemName: "fish.fill")
                    .font(.title3)
                    .foregroundStyle(AppPalette.deepLake)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppPalette.deepLake.opacity(0.08))
            .frame(width: 54, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(species.name)
                    .font(.headline)
                    .foregroundStyle(AppPalette.deepLake)
                Text(species.category)
                    .font(.caption)
                    .foregroundStyle(AppPalette.mistBlueGray)
                if let key = species.speciesKey {
                    Text(key)
                        .font(.caption2.monospaced())
                        .foregroundStyle(AppPalette.mistBlueGray)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
    }
}

private struct FishSpeciesDetailView: View {
    let species: FishGuideSpecies

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "fish.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(AppPalette.deepLake)
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .background(AppPalette.deepLake.opacity(0.07))
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 24))

                VStack(alignment: .leading, spacing: 8) {
                    Text(species.name)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(AppPalette.deepLake)
                    Text(species.category)
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.mistBlueGray)
                    Text(species.summary)
                        .font(.body)
                        .foregroundStyle(AppPalette.deepLake)
                }

                Label(
                    species.speciesKey.map { "模型类别键 · \($0)" } ?? "服务端鱼种 ID · \(species.id)",
                    systemImage: "number"
                )
                .font(.subheadline.monospaced())
                .foregroundStyle(AppPalette.deepLake)
            }
            .padding(20)
        }
        .background(AppPalette.lakeWhite)
        .navigationTitle("鱼种详情")
        .navigationBarTitleDisplayMode(.inline)
 }
}
struct RecognitionView: View {
 @State private var notice = "预览模式 · 不读取照片，不运行模型"
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                        ContentUnavailableView(
                            "选择一张鱼获照片",
                            systemImage: "camera.macro",
                            description: Text("使用相机拍摄，或从相册选择原始照片。")
                        )
                        .frame(maxWidth: .infinity, minHeight: 210)
                        .background(.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 22))
                    VStack(spacing: 12) {
                        Button {
 notice = "预览无法调用相机"
                        } label: {
                            Label("打开相机", systemImage: "camera")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppPalette.deepLake)

 Button { notice = "预览无法读取系统相册" } label: {
                            Label("从相册选择", systemImage: "photo.on.rectangle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(AppPalette.deepLake)
                        .accessibilityIdentifier("choose-photo")
                    }
 Text(notice).foregroundColor(AppPalette.deepLake)
                }
                .padding(20)
            }
            .background(AppPalette.lakeWhite.ignoresSafeArea())
            .navigationTitle("拍照识鱼")
            .navigationBarTitleDisplayMode(.inline)
 }
 }
}
