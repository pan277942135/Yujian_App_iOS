import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CatchDetailView: View {
    let record: SavedFishCatch
    @State private var showRemoteSync = false
    @State private var showEvidenceExporter = false
    @State private var showEvidencePreview = false
    @State private var evidenceDocument = RecognitionEvidenceDocument(data: Data())
    @State private var evidenceFilename = "recognition-evidence.zip"
    @State private var evidenceContents: RecognitionEvidenceZIPContents?
    @State private var evidenceError: String?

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
                        .accessibilityIdentifier("catch-detail-photo")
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
                    if record.entrySource == "recognition_candidate" {
                        Text("识别编号 · \(record.clientRecordID)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppPalette.mistBlueGray)
                            .accessibilityIdentifier("catch-detail-recognition-attempt-id")
                    }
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

                if record.entrySource == "recognition_candidate" {
                    Button {
                        beginEvidenceExport()
                    } label: {
                        Label("导出并打开本次识别 Evidence ZIP", systemImage: "doc.zipper")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppPalette.deepLake)
                    .accessibilityIdentifier("export-and-open-recognition-evidence")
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
        .fileExporter(
            isPresented: $showEvidenceExporter,
            document: evidenceDocument,
            contentType: .zip,
            defaultFilename: evidenceFilename
        ) { result in
            switch result {
            case let .success(url):
                do {
                    evidenceContents = try RecognitionEvidenceZIPContents.read(
                        from: url,
                        expectedAttemptID: record.clientRecordID
                    )
                    showEvidencePreview = true
                } catch {
                    evidenceError = "导出文件无法打开，或内容与当前鱼获记录编号不一致。"
                }
            case .failure:
                evidenceError = "Evidence ZIP 导出未完成。请重试并选择一个可写入的位置。"
            }
        }
        .sheet(isPresented: $showEvidencePreview) {
            if let evidenceContents {
                RecognitionEvidenceZIPPreview(contents: evidenceContents)
            }
        }
        .alert("Evidence ZIP", isPresented: evidenceErrorPresented) {
            Button("知道了", role: .cancel) { evidenceError = nil }
        } message: {
            Text(evidenceError ?? "请重试。")
        }
    }

    private var evidenceErrorPresented: Binding<Bool> {
        Binding(
            get: { evidenceError != nil },
            set: { if !$0 { evidenceError = nil } }
        )
    }

    private func beginEvidenceExport() {
        guard let url = RecognitionEvidenceExporter.confirmedEvidenceURL(attemptID: record.clientRecordID),
              FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url)
        else {
            evidenceError = "找不到这次识别已保存的 Evidence ZIP。"
            return
        }
        do {
            evidenceContents = try RecognitionEvidenceZIPContents.read(
                data: data,
                expectedAttemptID: record.clientRecordID
            )
            evidenceDocument = RecognitionEvidenceDocument(data: data)
            evidenceFilename = url.lastPathComponent
            showEvidenceExporter = true
        } catch {
            evidenceError = "本地 Evidence ZIP 校验失败，无法导出。"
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
