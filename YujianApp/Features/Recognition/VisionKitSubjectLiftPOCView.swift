import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

@available(iOS 17.0, *)
@MainActor
struct VisionKitSubjectLiftPOCView: View {
    @Environment(\.dismiss) private var dismiss

    let photo: PhotoDraft
    let recognition: NativeRecognitionResult

    @State private var interaction = ImageAnalysisInteraction()
    @State private var sourceImage: UIImage?
    @State private var analysis: ImageAnalysis?
    @State private var candidates: [VisionKitSubjectLiftCandidate] = []
    @State private var evidence: VisionKitSubjectLiftEvidence?
    @State private var selectedSubjectIndices: [Int] = []
    @State private var selectedSubjectPNG: Data?
    @State private var restoredMaskPNG: Data?
    @State private var liftedSubjectImage: UIImage?
    @State private var archiveURL: URL?
    @State private var imageViewSize = CGSize.zero
    @State private var hasStartedAnalysis = false
    @State private var hasAttemptedExtraction = false
    @State private var shouldStartAnalysis = false
    @State private var isAnalyzing = false
    @State private var isExtracting = false
    @State private var isExporting = false
    @State private var evidenceDocument = RecognitionEvidenceDocument(data: Data())
    @State private var exportFilename = "visionkit-subject-lift.zip"
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    init(photo: PhotoDraft, recognition: NativeRecognitionResult) {
        self.photo = photo
        self.recognition = recognition
        _sourceImage = State(initialValue: UIImage(data: photo.data))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    identityCard

                    if let sourceImage {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("长按鱼体提取主体，或点按图像中的鱼体选择 Subject。")
                                .font(.subheadline.weight(.medium))
                            GeometryReader { geometry in
                                VisionKitSubjectImageView(
                                    image: sourceImage,
                                    analysis: analysis,
                                    interaction: interaction
                                )
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .background(Color.black.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .simultaneousGesture(
                                    SpatialTapGesture().onEnded { value in
                                        selectSubject(at: value.location)
                                    }
                                )
                                .accessibilityIdentifier("visionkit-subject-source-image")
                                .onAppear { imageViewSize = geometry.size }
                                .onChange(of: geometry.size) { _, size in imageViewSize = size }
                            }
                            .frame(height: 330)
                            .accessibilityIdentifier("visionkit-subject-image-viewport")
                        }
                    } else {
                        ContentUnavailableView(
                            "照片无法读取",
                            systemImage: "photo.badge.exclamationmark",
                            description: Text("本次识别的照片数据不可解码。")
                        )
                        .frame(height: 220)
                    }

                    Button {
                        shouldStartAnalysis = true
                    } label: {
                        if isAnalyzing {
                            ProgressView("正在分析这张照片并读取 Subjects…")
                                .frame(maxWidth: .infinity)
                        } else if hasStartedAnalysis {
                            Label("本 Attempt 的分析已结束", systemImage: "checkmark")
                                .frame(maxWidth: .infinity)
                        } else {
                            Label("开始 VisionKit 图片分析", systemImage: "viewfinder")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(hasStartedAnalysis || isAnalyzing || sourceImage == nil)
                    .accessibilityIdentifier("visionkit-start-subject-analysis")

                    Text("每个识别 Attempt 只运行一次。请保持此页打开，完成选择、提取和导出；关闭后会读回已有 Evidence，不重复运行 VisionKit。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("visionkit-subject-single-attempt-note")

                    if isAnalyzing {
                        ProgressView("正在分析这张照片并读取 Subjects…")
                            .accessibilityIdentifier("visionkit-subject-analysis-progress")
                    }

                    if let evidence {
                        analysisSummary(evidence)
                    }

                    if !candidates.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("VisionKit Subjects（\(candidates.count)）")
                                .font(.headline)
                            ForEach(candidates, id: \.index) { candidate in
                                let bounds = candidate.evidence.boundsViewPoints
                                Button {
                                    selectedSubjectIndices = [candidate.index]
                                    saveSelection(method: "USER_SELECTED_SUBJECT_ROW")
                                } label: {
                                    HStack(alignment: .top) {
                                        Image(systemName: selectedSubjectIndices.contains(candidate.index)
                                              ? "checkmark.circle.fill"
                                              : "circle")
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Subject #\(candidate.index + 1)")
                                                .font(.subheadline.weight(.semibold))
                                            Text(String(
                                                format: "视图边界 x %.1f · y %.1f · w %.1f · h %.1f pt",
                                                bounds.x, bounds.y, bounds.width, bounds.height
                                            ))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(hasAttemptedExtraction)
                                .accessibilityIdentifier("visionkit-subject-candidate-\(candidate.index)")
                            }
                        }
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))

                        Button {
                            Task { await extractAutomaticallyMatchedSubject() }
                        } label: {
                            Label("按 DET_FISH BBOX 自动关联并提取", systemImage: "scope")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(
                            isAnalyzing
                                || isExtracting
                                || hasAttemptedExtraction
                                || evidence?.automaticSubjectAssociationStatus != "GEOMETRY_MATCHED_AUTOMATIC_SELECTION_UNVALIDATED"
                                || evidence?.automaticSubjectAssociation?.selectedSubjectIndices.count != 1
                        )
                        .accessibilityIdentifier("visionkit-extract-automatically-associated-subject")

                        Button {
                            captureHighlightedSubjects()
                        } label: {
                            Label("读取长按高亮 Subject", systemImage: "hand.tap")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isAnalyzing || isExtracting || hasAttemptedExtraction)
                        .accessibilityIdentifier("visionkit-read-highlighted-subjects")

                        Button {
                            Task { await extractSelectedSubject() }
                        } label: {
                            if isExtracting {
                                ProgressView("正在生成透明 PNG…")
                                    .frame(maxWidth: .infinity)
                        } else if hasAttemptedExtraction {
                            Label("本次主体提取已结束", systemImage: "checkmark")
                                .frame(maxWidth: .infinity)
                            } else {
                                Label("生成所选 Subject 透明 PNG", systemImage: "person.crop.rectangle")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isAnalyzing || isExtracting || hasAttemptedExtraction || selectedSubjectIndices.isEmpty)
                        .accessibilityIdentifier("visionkit-extract-selected-subject")
                    }

                    if let liftedSubjectImage {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("本次 VisionKit 输出（透明背景 PNG）")
                                .font(.headline)
                            Image(uiImage: liftedSubjectImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .frame(maxHeight: 330)
                                .padding(8)
                                .background(Color.gray.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
                                .accessibilityIdentifier("visionkit-lifted-subject-preview")
                            if let alpha = evidence?.alphaStatistics {
                                Text("Alpha 非透明像素 \(alpha.nonTransparentPixelCount) · 边界 \(alpha.nonTransparentBounds.map { "(\($0.minX), \($0.minY))–(\($0.maxX), \($0.maxY))" } ?? "空") · 8连通区域 \(alpha.connectedComponentCount8)")
                                    .font(.caption2.monospaced())
                                    .accessibilityIdentifier("visionkit-alpha-summary")
                            }
                            if let evidence {
                                Text("原图 Mask：\(evidence.maskRestoreStatus ?? "NOT_RUN") · 坐标：\(evidence.restoredMaskCoordinateMapping ?? "NOT_RUN")")
                                    .font(.caption2.monospaced())
                                    .accessibilityIdentifier("visionkit-original-mask-restore-status")
                            }
                        }
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    }

                    if let restoredMaskPNG, let restoredMaskImage = UIImage(data: restoredMaskPNG) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("原始照片坐标下的透明 Mask（诊断结果）")
                                .font(.headline)
                            Image(uiImage: restoredMaskImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .frame(maxHeight: 330)
                                .padding(8)
                                .background(Color.gray.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
                                .accessibilityIdentifier("visionkit-restored-original-alpha-mask")
                        }
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("visionkit-subject-status")
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("visionkit-subject-error")
                    }

                    if archiveURL != nil {
                        Button {
                            prepareEvidenceExport()
                        } label: {
                            Label("导出本次 VisionKit Evidence ZIP", systemImage: "doc.zipper")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("export-visionkit-subject-evidence")
                    }
                }
                .padding(18)
            }
            .background(AppPalette.lakeWhite.ignoresSafeArea())
            .navigationTitle("VisionKit 主体提取 POC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .disabled(isAnalyzing || isExtracting)
                }
            }
            .interactiveDismissDisabled(isAnalyzing || isExtracting)
        }
        .fileExporter(
            isPresented: $isExporting,
            document: evidenceDocument,
            contentType: .zip,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case let .success(url): statusMessage = "Evidence ZIP 已导出：\(url.lastPathComponent)"
            case .failure: errorMessage = "Evidence ZIP 导出未完成。"
            }
        }
        .task(id: shouldStartAnalysis) {
            guard shouldStartAnalysis else { return }
            await startAnalysisIfNeeded()
        }
    }

    private var identityCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("同一次真实识别 Attempt")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppPalette.deepLake)
            Text(recognition.timingContext.attemptID.uuidString.lowercased())
                .font(.caption2.monospaced())
                .accessibilityIdentifier("visionkit-subject-attempt-id")
            Text("Photo SHA256 · \(photo.imageSHA256)")
                .font(.caption2.monospaced())
                .textSelection(.enabled)
                .accessibilityIdentifier("visionkit-subject-photo-sha")
            Text("照片仅保留在本机；Evidence ZIP 不包含原始照片。选取主体后，Subject PNG 会写入该 Attempt 的本机 Evidence。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func analysisSummary(_ evidence: VisionKitSubjectLiftEvidence) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("分析状态：\(evidence.analysisStatus)")
            Text("VisionKit 支持：\(evidence.imageAnalyzerSupported ? "支持" : "不支持") · Subjects：\(evidence.subjectCount)")
            if let duration = evidence.analyzerDurationMilliseconds {
                Text(String(format: "Image decode %.1f ms · ImageAnalyzer %.1f ms · Subject discovery %.1f ms",
                            evidence.imagePreparationDurationMilliseconds ?? 0,
                            duration,
                            evidence.subjectDiscoveryDurationMilliseconds ?? 0))
            }
            if let extraction = evidence.extractionDurationMilliseconds {
                Text(String(format: "image(for:) %.1f ms · PNG %.1f ms · Alpha scan %.1f ms · total %.1f ms",
                            evidence.imageForDurationMilliseconds ?? 0,
                            evidence.pngEncodingDurationMilliseconds ?? 0,
                            evidence.alphaAnalysisDurationMilliseconds ?? 0,
                            extraction))
            }
            Text("Subject bounds 类型只表示几何区域；公开 API 不提供鱼类语义分类。")
                .foregroundStyle(.secondary)
            Text("BBOX 关联：\(evidence.automaticSubjectAssociationStatus) · 原图 Mask 恢复：\(evidence.maskRestoreStatus ?? "NOT_RUN") · FishPath：未生成")
                .foregroundStyle(.secondary)
            Text("无需用户点选的 image(for:)：\(evidence.automaticExtractionStatus ?? "NOT_RUN")")
                .foregroundStyle(.secondary)
            if let failure = evidence.failure {
                Text("失败代码：\(failure.errorDomain) · \(failure.errorCode)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.red)
            }
        }
        .font(.caption)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("visionkit-subject-analysis-summary")
    }

    private func startAnalysisIfNeeded() async {
        guard !hasStartedAnalysis, imageViewSize.width > 0, imageViewSize.height > 0 else { return }
        hasStartedAnalysis = true

        do {
            if let previous = try VisionKitSubjectLiftEvidenceStore.loadExisting(
                attemptID: recognition.timingContext.attemptID.uuidString.lowercased(),
                expectedPhotoSHA256: recognition.timingContext.photoSHA256
            ) {
                evidence = previous.evidence
                selectedSubjectPNG = previous.png
                restoredMaskPNG = previous.restoredMaskPNG
                liftedSubjectImage = previous.png.flatMap(UIImage.init(data:))
                selectedSubjectIndices = previous.evidence.selectedSubjectIndices
                hasAttemptedExtraction = previous.evidence.extractionStatus != "NOT_STARTED"
                archiveURL = previous.archiveURL
                statusMessage = "已读取此 Attempt 的本机 POC Evidence；为避免重复分析，没有再次调用 VisionKit。"
                return
            }
        } catch {
            errorMessage = "已存在的 POC Evidence 无法通过 Attempt、照片 SHA 或 ZIP 校验；本次不重复运行：\(error.localizedDescription)"
            return
        }

        isAnalyzing = true
        statusMessage = nil
        errorMessage = nil
        defer { isAnalyzing = false }

        do {
            let result = try await VisionKitSubjectLiftProvider.analyze(
                photo: photo,
                recognition: recognition,
                imageViewSize: imageViewSize,
                interaction: interaction
            )
            guard !Task.isCancelled else { return }
            analysis = result.analysis
            candidates = result.candidates
            var updated = result.evidence
            updated.status = candidates.isEmpty ? "ANALYSIS_COMPLETED_NO_SUBJECTS" : "SUBJECTS_AVAILABLE"
            evidence = updated
            try persistEvidence()
            statusMessage = candidates.isEmpty
                ? "分析已完成，但没有可用 Subject；未生成轮廓。"
                : "分析完成。请点按鱼体或长按主体，再导出实际 Subject 图像。"
        } catch {
            guard !Task.isCancelled else { return }
            var failure = VisionKitSubjectLiftProvider.failureEvidence(
                photo: photo,
                recognition: recognition,
                error: error
            )
            failure.status = "ANALYSIS_FAILED"
            evidence = failure
            errorMessage = error.localizedDescription
            do { try persistEvidence() }
            catch { statusMessage = "诊断已生成，但 ZIP 写入失败：\(error.localizedDescription)" }
        }
    }

    private func selectSubject(at point: CGPoint) {
        guard analysis != nil, !isAnalyzing, !hasAttemptedExtraction, !candidates.isEmpty else { return }
        Task { @MainActor in
            guard let subject = await interaction.subject(at: point),
                  let candidate = candidates.first(where: { $0.subject == subject })
            else {
                statusMessage = "触点处没有可选择的 Subject。"
                return
            }
            selectedSubjectIndices = [candidate.index]
            saveSelection(method: "USER_TAPPED_IMAGE_AND_SUBJECT_AT_POINT")
        }
    }

    private func extractAutomaticallyMatchedSubject() async {
        guard !isAnalyzing, !isExtracting, !hasAttemptedExtraction,
              var evidence,
              evidence.automaticSubjectAssociationStatus == "GEOMETRY_MATCHED_AUTOMATIC_SELECTION_UNVALIDATED",
              let subjectIndex = evidence.automaticSubjectAssociation?.selectedSubjectIndices.first
        else { return }
        selectedSubjectIndices = [subjectIndex]
        evidence.selectedSubjectIndices = selectedSubjectIndices
        evidence.selectionMethod = "DET_FISH_BBOX_GEOMETRY_MATCHER_NO_USER_SELECTION"
        evidence.interactiveSubjectStatus = "NO_USER_SELECTION_AUTOMATIC_ROUTE_ATTEMPTED"
        evidence.automaticExtractionStatus = "IMAGE_FOR_ATTEMPT_STARTED"
        self.evidence = evidence
        do { try persistEvidence() }
        catch { errorMessage = "自动关联诊断无法写入本机 Evidence：\(error.localizedDescription)" }
        await extractSelectedSubject(selectionMethod: "DET_FISH_BBOX_GEOMETRY_MATCHER_NO_USER_SELECTION")
    }

    private func captureHighlightedSubjects() {
        guard !hasAttemptedExtraction else { return }
        let highlighted = interaction.highlightedSubjects
        let indices = candidates.filter { highlighted.contains($0.subject) }.map(\.index)
        guard !indices.isEmpty else {
            statusMessage = "当前没有 VisionKit 长按高亮的 Subject。请直接点按鱼体选择。"
            return
        }
        selectedSubjectIndices = indices
        saveSelection(method: "USER_LONG_PRESS_IMAGE_SUBJECT_HIGHLIGHTED_SUBJECTS")
    }

    private func saveSelection(method: String) {
        guard var evidence else { return }
        evidence.selectedSubjectIndices = selectedSubjectIndices
        evidence.interactiveSubjectStatus = "USER_SELECTED_SUBJECT"
        evidence.selectionMethod = method
        evidence.status = "SUBJECT_SELECTED"
        evidence.failure = nil
        self.evidence = evidence
        statusMessage = "已选择 Subject #\(selectedSubjectIndices.map { String($0 + 1) }.joined(separator: ", "))（\(method)）。"
        do { try persistEvidence() }
        catch { errorMessage = "选择诊断无法写入本机 Evidence：\(error.localizedDescription)" }
    }

    private func extractSelectedSubject(selectionMethod: String? = nil) async {
        guard !isExtracting, !hasAttemptedExtraction, !selectedSubjectIndices.isEmpty, var evidence else { return }
        hasAttemptedExtraction = true
        isExtracting = true
        errorMessage = nil
        defer { isExtracting = false }

        do {
            let output = try await VisionKitSubjectLiftProvider.lift(
                candidates: candidates,
                selectedIndices: selectedSubjectIndices,
                interaction: interaction
            )
            selectedSubjectPNG = output.pngData
            restoredMaskPNG = output.restoration.transparentPNG
            liftedSubjectImage = output.image
            let wasAutomaticallyAssociated = selectionMethod == "DET_FISH_BBOX_GEOMETRY_MATCHER_NO_USER_SELECTION"
            evidence.status = output.alpha.nonTransparentPixelCount > 0
                ? "SUBJECT_PNG_READY_DIAGNOSTIC_ONLY"
                : "SUBJECT_PNG_EMPTY_ALPHA"
            evidence.interactiveSubjectStatus = wasAutomaticallyAssociated
                ? (output.alpha.nonTransparentPixelCount > 0 ? "NO_USER_SELECTION_SUBJECT_PNG_READY" : "NO_USER_SELECTION_EMPTY_ALPHA")
                : (output.alpha.nonTransparentPixelCount > 0 ? "OUTPUT_READY_PENDING_USER_VISUAL_REVIEW" : "FAILED_EMPTY_ALPHA")
            evidence.extractionStatus = output.alpha.nonTransparentPixelCount > 0
                ? "IMAGE_FOR_RETURNED_PNG"
                : "EMPTY_ALPHA"
            evidence.extractionDurationMilliseconds = output.totalDurationMilliseconds
            evidence.imageForDurationMilliseconds = output.imageForDurationMilliseconds
            evidence.pngEncodingDurationMilliseconds = output.pngEncodingDurationMilliseconds
            evidence.alphaAnalysisDurationMilliseconds = output.alphaAnalysisDurationMilliseconds
            evidence.selectedSubjectIndices = selectedSubjectIndices
            if let selectionMethod {
                evidence.selectionMethod = selectionMethod
            }
            if selectionMethod == "DET_FISH_BBOX_GEOMETRY_MATCHER_NO_USER_SELECTION" {
                evidence.automaticExtractionStatus = output.alpha.nonTransparentPixelCount > 0
                    ? "IMAGE_FOR_RETURNED_WITHOUT_USER_SELECTION"
                    : "IMAGE_FOR_RETURNED_EMPTY_ALPHA"
            } else if evidence.automaticExtractionStatus == nil {
                evidence.automaticExtractionStatus = "NOT_RUN"
            }
            evidence.selectedSubjectImageFile = "subject-selected.png"
            evidence.selectedSubjectImageSha256 = VisionKitSubjectLiftProvider.sha256(output.pngData)
            evidence.selectedSubjectImagePixelSize = SizeEvidence(
                width: output.alpha.width,
                height: output.alpha.height
            )
            evidence.alphaStatistics = output.alpha
            evidence.maskRestoreStatus = output.restoration.status
            evidence.restoredMaskCoordinateMapping = output.restoration.coordinateMapping
            evidence.restoredMaskSize = SizeEvidence(
                width: output.restoration.width,
                height: output.restoration.height
            )
            evidence.restoredMaskPixelCount = output.restoration.nonTransparentPixelCount
            evidence.restoredMaskBounds = output.restoration.nonTransparentBounds
            evidence.restoredMaskFile = output.restoration.transparentPNG == nil
                ? nil
                : "restored-original-alpha-mask.png"
            evidence.restoredMaskSha256 = output.restoration.transparentPNG.map(VisionKitSubjectLiftProvider.sha256)
            evidence.manualVisualReviewStatus = "PENDING_USER_ON_DEVICE"
            evidence.failure = output.alpha.nonTransparentPixelCount > 0
                ? nil
                : VisionKitFailureEvidence(
                    errorDomain: "VisionKitSubjectLift",
                    errorCode: 1,
                    errorType: "EMPTY_ALPHA_OUTPUT"
                )
            self.evidence = evidence
            try persistEvidence()
            statusMessage = output.alpha.nonTransparentPixelCount > 0
                ? "Subject PNG 与 Alpha 已保存；原图 Mask 恢复状态：\(output.restoration.status)。需在真实 iPhone 核实裁剪坐标后才能显示轮廓。"
                : "PNG 没有非透明像素；未绘制或登记任何轮廓。"
        } catch {
            evidence.status = "SUBJECT_EXTRACTION_FAILED"
            evidence.extractionStatus = "FAILED"
            evidence.interactiveSubjectStatus = "EXTRACTION_FAILED"
            if selectionMethod == "DET_FISH_BBOX_GEOMETRY_MATCHER_NO_USER_SELECTION" {
                evidence.automaticExtractionStatus = "IMAGE_FOR_FAILED"
            }
            evidence.failure = VisionKitFailureEvidence(
                errorDomain: (error as NSError).domain,
                errorCode: (error as NSError).code,
                errorType: String(describing: type(of: error))
            )
            self.evidence = evidence
            errorMessage = error.localizedDescription
            do { try persistEvidence() }
            catch { statusMessage = "提取失败且诊断 ZIP 写入失败：\(error.localizedDescription)" }
        }
    }

    private func persistEvidence() throws {
        guard let evidence else { return }
        archiveURL = try VisionKitSubjectLiftEvidenceStore.persist(
            evidence: evidence,
            selectedSubjectPNG: selectedSubjectPNG,
            restoredMaskPNG: restoredMaskPNG
        )
        exportFilename = archiveURL?.lastPathComponent ?? "visionkit-subject-lift.zip"
    }

    private func prepareEvidenceExport() {
        guard let archiveURL else { return }
        do {
            evidenceDocument = RecognitionEvidenceDocument(data: try Data(contentsOf: archiveURL))
            isExporting = true
        } catch {
            errorMessage = "无法读取本机 Evidence ZIP：\(error.localizedDescription)"
        }
    }
}

@available(iOS 17.0, *)
@MainActor
private struct VisionKitSubjectImageView: UIViewRepresentable {
    let image: UIImage
    let analysis: ImageAnalysis?
    let interaction: ImageAnalysisInteraction

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: image)
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = true
        view.clipsToBounds = true
        view.addInteraction(interaction)
        interaction.preferredInteractionTypes = [.imageSubject]
        view.accessibilityIdentifier = "visionkit-subject-interaction-image-view"
        bind(analysis, to: interaction, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        view.image = image
        bind(analysis, to: interaction, coordinator: context.coordinator)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func bind(
        _ analysis: ImageAnalysis?,
        to interaction: ImageAnalysisInteraction,
        coordinator: Coordinator
    ) {
        guard let analysis else { return }
        if interaction.analysis !== analysis { interaction.analysis = analysis }
        coordinator.boundAnalysis = analysis
    }

    final class Coordinator {
        var boundAnalysis: ImageAnalysis?
    }
}
