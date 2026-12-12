import SwiftUI
import UIKit

struct CatchDetailView: View {
    let record: SavedFishCatch
    @State private var showRemoteSync = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let fileURL = CatchPhotoStorage.fileURL(for: record.imageFileName),
                   let image = UIImage(contentsOfFile: fileURL.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                }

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
                    if let predictedSpeciesName = record.predictedSpeciesName {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("模型原始预测 · \(predictedSpeciesName)")
                                .font(.subheadline)
                            if let predictedSpeciesKey = record.predictedSpeciesKey {
                                Text("\(predictedSpeciesKey) · 类别索引 \(record.predictedClassIndex ?? -1)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(AppPalette.mistBlueGray)
                            }
                            if let predictedConfidence = record.predictedConfidence {
                                Text(String(format: "置信度 %.1f%%", predictedConfidence * 100))
                                    .font(.caption)
                                    .foregroundStyle(AppPalette.mistBlueGray)
                            }
                            if record.predictedSpeciesKey.map({ record.speciesKey != $0 }) == true {
                                Text("最终鱼种由你确认 · \(record.speciesName)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppPalette.deepLake)
                            }
                        }
                        .accessibilityIdentifier("catch-recognition-provenance")
                    }
                    Text(record.capturedAt.formatted(date: .long, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.mistBlueGray)
                }

                if let length = record.lengthCentimeters {
                    detailRow("长度", value: "\(length.formatted()) 厘米")
                }
                if let weight = record.weightKilograms {
                    detailRow("重量", value: "\(weight.formatted()) 千克")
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if record.serverCatchID != nil {
                    Label("已同步", systemImage: "checkmark.icloud.fill")
                        .font(.caption)
                        .foregroundStyle(AppPalette.deepLake)
                } else {
                    Button {
                        showRemoteSync = true
                    } label: {
                        Label("同步", systemImage: "icloud.and.arrow.up")
                    }
                    .accessibilityIdentifier("open-catch-sync")
                }
            }
        }
        .sheet(isPresented: $showRemoteSync) {
            CatchRemoteSyncView(record: record)
        }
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
