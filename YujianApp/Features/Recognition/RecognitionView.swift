import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import YujianDomain

struct RecognitionView: View {
    @Binding var capture: CaptureRequest?
    @Binding var selectedTab: AppTab
    @State private var showLibrary = false
    @State private var fromHome = false
    @State private var cameraStarted: TimeInterval?

    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedPhoto: PhotoDraft?
    @State private var selection = PhotoSelection()
    @State private var isLoadingPhoto = false
    @State private var showCamera = false
    @State private var showCameraUnavailable = false
    @State private var showCatchForm = false
    @State private var errorMessage: String?
    @State private var runtimeErrorMessage: String?
    @State private var isRunningRecognition = false
    @State private var recognitionResult: NativeRecognitionResult?
    @Environment(\.scenePhase) private var scene
    @AppStorage("yujian.account.username") private var account = ""
    @State private var loading: Task<Void, Never>?
    @State private var preparing: Task<Void, Never>?
    @State private var visionTask: Task<Void, Never>?
    @State private var activeRecognitionAttemptID: UUID?
    @State private var recognitionTask: Task<Void, Never>?
    @State private var recordedResultAppearances: Set<UUID> = []
    @State private var didLoadUITestFixture = false
    @State private var lastEvidenceContext: RecognitionTimingContext?
    @State private var lastFailureCode: String?
    @State private var isPreparingEvidence = false
    @State private var showEvidenceExporter = false
    @State private var evidenceDocument = RecognitionEvidenceDocument(data: Data())
    @State private var evidenceFilename = "recognition-evidence.zip"
    @State private var evidenceExportMessage: String?
    @State private var visionPOCSummary: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let selectedPhoto {
                        selectedPhotoCard(selectedPhoto)
                    } else {
                        ContentUnavailableView(
                            "选择一张鱼获照片",
                            systemImage: "camera.macro",
                            description: Text("使用相机拍摄，或从相册选择原始照片。")
                        )
                        .frame(maxWidth: .infinity, minHeight: 210)
                        .background(.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 22))
                    }

                    VStack(spacing: 12) {
                        Button {
                            if CameraCapture.available {
                                showCamera = true
                            } else {
                                showCameraUnavailable = true
                            }
                        } label: {
                            Label("打开相机", systemImage: "camera")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppPalette.deepLake)

                        PhotosPicker(selection: $selectedItem, matching: .images) {
                            Label("从相册选择", systemImage: "photo.on.rectangle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(AppPalette.deepLake)
                        .accessibilityIdentifier("choose-photo")
                    }

                    if isLoadingPhoto {
                        ProgressView("正在读取照片…")
                            .frame(maxWidth: .infinity)
                    }

                    if RecognitionAdmission.isEnabled {
                        if isRunningRecognition {
                            ProgressView("正在运行本地识别…")
                                .frame(maxWidth: .infinity)
                                .accessibilityIdentifier("recognition-running")
                        }
                        if let recognitionResult {
                            recognitionResultCard(recognitionResult)
                        }
                        if lastEvidenceContext != nil {
                            Button {
                                Task { await prepareEvidenceExport() }
                            } label: {
                                if isPreparingEvidence {
                                    ProgressView("正在整理本次识别证据…")
                                        .frame(maxWidth: .infinity)
                                } else {
                                    Label("导出诊断 Evidence ZIP", systemImage: "doc.zipper")
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(isPreparingEvidence)
                            .accessibilityIdentifier("export-recognition-evidence")
                            if let evidenceExportMessage {
                                Text(evidenceExportMessage)
                                    .font(.caption)
                                    .foregroundStyle(AppPalette.deepLake)
                                    .accessibilityIdentifier("evidence-export-status")
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("自动识别等待验证")
                                .font(.headline)
                                .foregroundStyle(AppPalette.deepLake)
                            Text("模型推理候选功能尚未通过 Android/iOS 一致性验收。当前可以手动选择鱼种并保存鱼获。")
                                .font(.subheadline)
                                .foregroundStyle(AppPalette.mistBlueGray)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
                    }

                    if selectedPhoto != nil {
                        Button {
                            showCatchForm = true
                        } label: {
                            Label("手动记录这条鱼获", systemImage: "square.and.pencil")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppPalette.warmGold)
                        .accessibilityIdentifier("record-selected-catch")
                    }
                }
                .padding(20)
            }
            .background(AppPalette.lakeWhite.ignoresSafeArea())
            .navigationTitle("拍照识鱼")
            .navigationBarTitleDisplayMode(.inline)
            .photosPicker(isPresented:$showLibrary, selection:$selectedItem, matching:.images)
            .onChange(of: capture, initial:true) { _, request in
                guard let request else {return}
                capture=nil
                fromHome=true
                switch request {
                case .album:
                    selectedItem=nil
                    showLibrary=true
                case .camera(let start):
                    if CameraCapture.available {
                        cameraStarted=start
                        showCamera=true
                    } else {
                        showCameraUnavailable=true
                    }
                }
            }
            .onChange(of:showLibrary) { _, shown in
                if !shown && fromHome && selectedItem==nil {
                    selectedTab = .home
                    fromHome=false
                }
            }
            .onChange(of: selectedItem) { _, item in
                guard let item else { return }
                fromHome=false
                selectedItem = nil
                cancelRecognition()
                let startedAt = RecognitionTimepoint.now
                let loadAttemptID = selection.begin()
                loading = Task { await loadPhoto(from: item, loadAttemptID: loadAttemptID, startedAt: startedAt) }
            }
            .fullScreenCover(isPresented: $showCamera, onDismiss:{
                cameraStarted=nil
                if fromHome {selectedTab = .home;fromHome=false}
            }) {
                CameraImagePicker(
                    isPresented: $showCamera,
                    started: cameraStarted,
                    onImagePicked: { data in
                        fromHome=false
                        acceptPhoto(data, pickerStartedAt: RecognitionTimepoint.now)
                    },
                    onFailure: { fromHome=false; errorMessage = $0 }
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showCatchForm) {
                if let selectedPhoto {
                    CatchComposerView(
                        photo: selectedPhoto,
                        recognition: RecognitionAdmission.isEnabled && recognitionResult?.predictions.isEmpty == false
                            ? recognitionResult
                            : nil
                    )
                }
            }
            .alert("相机不可用", isPresented: $showCameraUnavailable) {
                Button("知道了", role: .cancel) {if fromHome {fromHome=false;selectedTab = .home}}
            } message: {
                Text("请在系统设置中检查相机权限，或从相册选择照片。")
            }
            .alert("无法读取照片", isPresented: errorAlertPresented) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "请重试。")
            }
            .alert("模型联调失败", isPresented: runtimeErrorAlertPresented) {
                Button("知道了", role: .cancel) { runtimeErrorMessage = nil }
            } message: {
                Text(runtimeErrorMessage ?? "请重试。")
            }
            .fileExporter(
                isPresented: $showEvidenceExporter,
                document: evidenceDocument,
                contentType: .zip,
                defaultFilename: evidenceFilename
            ) { result in
                switch result {
                case let .success(url):
                    evidenceExportMessage = "已导出本次识别的 Evidence：\(url.lastPathComponent)"
                case .failure:
                    evidenceExportMessage = "Evidence 导出未完成。请重试并选择一个可写入的位置。"
                }
            }
            .onChange(of: selectedTab) { _, tab in
                if tab != .recognition { cancelRecognition() }
            }
            .onChange(of: scene) { _, phase in
                if phase == .background { cancelRecognition() }
            }
            .onChange(of: account) { _, _ in
                cancelRecognition()
                showCamera = false
                showLibrary = false
                showEvidenceExporter = false
                evidenceDocument = RecognitionEvidenceDocument(data: Data())
                evidenceExportMessage = nil
                showCatchForm = false
                selectedPhoto = nil
                selectedItem = nil
                recognitionResult = nil
                lastEvidenceContext = nil
            }
            .onDisappear {
                if !showCamera && !showCatchForm && !showLibrary { cancelRecognition() }
            }
            .onAppear(perform: loadUITestFixtureIfRequested)
        }
    }

    private var errorAlertPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func selectedPhotoCard(_ photo: PhotoDraft) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CatchImage(data: photo.data, digest: photo.imageSHA256)
                .frame(maxWidth: .infinity)
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 18))

            HStack {
                if let width = photo.pixelWidth, let height = photo.pixelHeight {
                    Text("\(width) × \(height)")
                }
                Spacer()
                Text(String(photo.imageSHA256.prefix(12)))
                    .font(.caption.monospaced())
            }
            .font(.caption)
            .foregroundStyle(AppPalette.mistBlueGray)
        }
        .padding(12)
        .background(.white, in: RoundedRectangle(cornerRadius: 22))
    }

    @MainActor
    private func loadPhoto(from item: PhotosPickerItem, loadAttemptID: UUID, startedAt: RecognitionTimepoint) async {
        guard selection.owns(loadAttemptID) else { return }
        isLoadingPhoto = true
        defer {
            if selection.owns(loadAttemptID) {
                isLoadingPhoto = false
                selection.finish(loadAttemptID)
            }
        }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw PhotoLoadError.emptyImage
            }
            guard selection.owns(loadAttemptID) else { return }
            acceptPhoto(data, pickerStartedAt: startedAt)
        } catch {
            if selection.owns(loadAttemptID) {
                errorMessage = "无法读取所选照片。请选择另一张图片后重试。"
            }
        }
    }

    private func acceptPhoto(_ data: Data, pickerStartedAt: RecognitionTimepoint = .now) {
        cancelRecognition()
        let preparationAttemptID = selection.begin()
        isLoadingPhoto = true
        preparing = Task {
            defer { selection.finish(preparationAttemptID) }
            guard selection.owns(preparationAttemptID) else { return }
            let photo = await PhotoPreparation.shared.prepare(data)
            guard let photo, selection.owns(preparationAttemptID) else { return }
            let preparedAt = RecognitionTimepoint.now
            selectedPhoto = photo
            isLoadingPhoto = false
            recognitionResult = nil
            runtimeErrorMessage = nil
            lastEvidenceContext = nil
            lastFailureCode = nil
            visionPOCSummary = nil
            let recognitionAttemptID = RecognitionAdmission.isEnabled ? UUID() : photo.id
            let context = RecognitionTimingContext(
                sessionID: photo.id,
                attemptID: recognitionAttemptID,
                imageID: photo.id.uuidString,
                photoSHA256: photo.imageSHA256,
                detectorModelVersion: RecognitionAdmission.isEnabled ? "DET_FISH_v0.3" : nil,
                detectorModelSHA256: RecognitionAdmission.isEnabled
                    ? "98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1"
                    : nil,
                classifierModelVersion: RecognitionAdmission.isEnabled ? "MODEL_CROP_M1_v0.2" : nil,
                classifierModelSHA256: RecognitionAdmission.isEnabled
                    ? "29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18"
                    : nil,
                runtimeVersion: RecognitionAdmission.isEnabled
                    ? "onnxruntime_objc 1.29.0; TensorFlowLiteSwift 2.17.0"
                    : nil
            )
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "IMAGE_INGESTION",
                stage: .imagePicker,
                startedAt: pickerStartedAt,
                endedAt: preparedAt
            )
            guard selection.owns(preparationAttemptID) else { return }
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "IMAGE_INGESTION",
                stage: .photoReady,
                startedAt: pickerStartedAt,
                endedAt: preparedAt
            )
            guard selection.owns(preparationAttemptID) else { return }
            await RecognitionDiagnostics.recordMemory(context: context, phase: "photo_ready")
            guard selection.owns(preparationAttemptID) else { return }
            if RecognitionAdmission.isEnabled {
                startRecognition(for: photo, attemptID: recognitionAttemptID)
            }
        }
    }

    private func cancelRecognition() {
        recognitionResult?.contour?.revoke()
        activeRecognitionAttemptID = nil
        selection.invalidate()
        isLoadingPhoto = false
        loading?.cancel()
        preparing?.cancel()
        visionTask?.cancel()
        recognitionTask?.cancel()
        loading = nil
        preparing = nil
        visionTask = nil
        recognitionTask = nil
        isRunningRecognition = false
    }

    private func loadUITestFixtureIfRequested() {
        guard !didLoadUITestFixture,
              RecognitionAdmission.requested("--recognition-test-fixture")
        else { return }
        didLoadUITestFixture = true
        guard let encoded = ProcessInfo.processInfo.environment["YUJIAN_TEST_IMAGE_BASE64"],
              let data = Data(base64Encoded: encoded),
              !data.isEmpty
        else {
            errorMessage = "测试照片未能加载。"
            return
        }
        acceptPhoto(data)
    }

    private func recognitionResultCard(_ result: NativeRecognitionResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本地模型候选结果 · 一致性验证中")
                .font(.headline)
                .foregroundStyle(AppPalette.deepLake)
            Text("检测状态：\(recognitionStatusText(result.assessment.status))")
                .font(.subheadline.weight(.semibold))
            if let detection = result.assessment.primary {
                Text(String(format: "鱼框置信度：%.1f%%", detection.confidence * 100))
                    .font(.subheadline)
            }
            if result.predictions.isEmpty {
                Text("当前检测质量门未允许分类。")
                    .font(.subheadline)
                    .foregroundStyle(AppPalette.mistBlueGray)
            } else {
                ForEach(Array(result.predictions.enumerated()), id: \.element.classIndex) { rank, prediction in
                    HStack {
                        Text("Top \(rank + 1) · \(prediction.commonNameZh)")
                            .accessibilityIdentifier("recognition-top-\(rank + 1)")
                        Spacer()
                        Text(String(format: "%.1f%%", prediction.confidence * 100))
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                }
            }
            Text("检测器 \(result.detectorModelVersion) · 分类器 \(result.classifierModelVersion)")
                .font(.caption)
                .foregroundStyle(AppPalette.mistBlueGray)
            Text("照片 SHA256 · \(result.timingContext.photoSHA256)")
                .font(.caption2.monospaced())
                .foregroundStyle(AppPalette.mistBlueGray)
                .accessibilityIdentifier("recognition-result-photo-sha")
            if let classifier = result.classifierEvidence {
                Text("输入 \(classifier.inputTensorShape) · 输出 \(classifier.outputTensorShape) · 15 logits")
                    .font(.caption2.monospaced())
                    .foregroundStyle(AppPalette.mistBlueGray)
                    .accessibilityIdentifier("classifier-tensor-contract")
            }
            if let visionPOCSummary {
                Text("Vision SeedBox POC：\(visionPOCSummary)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(AppPalette.mistBlueGray)
                    .accessibilityIdentifier("vision-seedbox-poc-summary")
            }
            if result.predictions.first != nil {
                Button {
                    showCatchForm = true
                } label: {
                    Label("确认鱼种并填写鱼获", systemImage: "square.and.pencil")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppPalette.deepLake)
                .accessibilityIdentifier("open-recognition-result-form")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityIdentifier("recognition-result")
        .onAppear {
            guard recordedResultAppearances.insert(result.timingContext.attemptID).inserted else { return }
            Task {
                await RecognitionDiagnostics.record(
                    context: result.timingContext,
                    modelVersion: "\(result.detectorModelVersion)+\(result.classifierModelVersion)",
                    stage: .resultViewAppear,
                    startedAt: result.completedAt,
                    endedAt: RecognitionTimepoint.now
                )
            }
        }
    }

    private var runtimeErrorAlertPresented: Binding<Bool> {
        Binding(
            get: { runtimeErrorMessage != nil },
            set: { if !$0 { runtimeErrorMessage = nil } }
        )
    }

    @MainActor
    private func prepareEvidenceExport() async {
        guard let context = lastEvidenceContext, !isPreparingEvidence else { return }
        isPreparingEvidence = true
        evidenceExportMessage = nil
        defer { isPreparingEvidence = false }
        do {
            let export = try await RecognitionEvidenceExporter.build(
                context: context,
                result: recognitionResult,
                failureCode: lastFailureCode
            )
            guard lastEvidenceContext?.attemptID == context.attemptID else { return }
            evidenceDocument = export.document
            evidenceFilename = export.filename
            if RecognitionAdmission.requested("--recognition-test-export-evidence") {
                _ = try RecognitionEvidenceExporter.persistForUITest(
                    export.document,
                    filename: export.filename
                )
                evidenceExportMessage = "Evidence ZIP 已写入测试验证目录。"
            } else {
                showEvidenceExporter = true
            }
        } catch {
            guard lastEvidenceContext?.attemptID == context.attemptID else { return }
            evidenceExportMessage = "当前识别尝试的诊断记录不完整，暂时无法导出。"
        }
    }

    private func startRecognition(for photo: PhotoDraft, attemptID: UUID) {
        guard !Task.isCancelled, selectedPhoto?.id == photo.id else { return }
        activeRecognitionAttemptID = attemptID
        recognitionTask = Task { await runRecognition(for: photo, attemptID: attemptID) }
    }

    private func runRecognition(for photo: PhotoDraft, attemptID: UUID) async {
        guard activeRecognitionAttemptID == attemptID else { return }
        isRunningRecognition = true
        recognitionResult = nil
        let timingContext = RecognitionTimingContext(
            sessionID: photo.id,
            attemptID: attemptID,
            imageID: photo.id.uuidString,
            photoSHA256: photo.imageSHA256,
            detectorModelVersion: "DET_FISH_v0.3",
            detectorModelSHA256: "98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1",
            classifierModelVersion: "MODEL_CROP_M1_v0.2",
            classifierModelSHA256: "29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18",
            runtimeVersion: "onnxruntime_objc 1.29.0; TensorFlowLiteSwift 2.17.0"
        )
        let attemptStartedAt = RecognitionTimepoint.now
        lastEvidenceContext = timingContext
        lastFailureCode = nil
        await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "attempt_start")
        defer {
            if activeRecognitionAttemptID == attemptID {
                isRunningRecognition = false
                recognitionTask = nil
                activeRecognitionAttemptID = nil
            }
        }
        do {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: "NATIVE_PIPELINE",
                stage: .recognitionAttemptStart,
                startedAt: attemptStartedAt,
                endedAt: RecognitionTimepoint.now
            )
            try Task.checkCancellation()
            let recognitionRuntime = try await RuntimePool.acquire()
            await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "runtime_initialized")
            try Task.checkCancellation()
            let input = RecognitionPhoto(
                bytes: photo.data,
                imageID: photo.id.uuidString,
                imageSHA256: photo.imageSHA256
            )
            let attempt = RecognitionAttempt(
                sessionID: photo.id,
                attemptID: attemptID,
                photo: input
            )
            let result = try await recognitionRuntime.recognize(attempt: attempt)
            guard !Task.isCancelled,
                  activeRecognitionAttemptID == attemptID,
                  selectedPhoto?.id == photo.id
            else {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "NATIVE_PIPELINE",
                    stage: .attemptCancelled,
                    startedAt: attemptStartedAt,
                    endedAt: RecognitionTimepoint.now,
                    status: .cancelled,
                    failureReason: .userCancelled
                )
                return
            }
            recognitionResult = result
            lastEvidenceContext = result.timingContext
            await RecognitionDiagnostics.record(
                context: result.timingContext,
                modelVersion: "NATIVE_PIPELINE",
                stage: .resultDataReady,
                startedAt: result.completedAt,
                endedAt: RecognitionTimepoint.now
            )
            await RecognitionDiagnostics.recordMemory(context: result.timingContext, phase: "result_data_ready")
            guard !Task.isCancelled, activeRecognitionAttemptID == attemptID, selectedPhoto?.id == photo.id else { return }
            #if compiler(>=6.2)
            if RecognitionAdmission.requested("--vision-seedbox-poc") {
                visionTask = Task { await runVisionSeedBoxPOC(photo: photo, result: result) }
            }
            #endif
            let attemptEndedAt = RecognitionTimepoint.now
            await RecognitionDiagnostics.record(
                context: result.timingContext,
                modelVersion: "NATIVE_PIPELINE",
                stage: .attemptComplete,
                startedAt: attemptStartedAt,
                endedAt: attemptEndedAt
            )
            guard !Task.isCancelled, activeRecognitionAttemptID == attemptID, selectedPhoto?.id == photo.id else { return }
            if !result.predictions.isEmpty {
                showCatchForm = true
            }
        } catch {
            if Task.isCancelled || error is CancellationError {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "NATIVE_PIPELINE",
                    stage: .attemptCancelled,
                    startedAt: attemptStartedAt,
                    endedAt: RecognitionTimepoint.now,
                    status: .cancelled,
                    failureReason: .userCancelled
                )
            } else if activeRecognitionAttemptID == attemptID, selectedPhoto?.id == photo.id {
                let failedAt = RecognitionTimepoint.now
                lastFailureCode = "INFERENCE_FAILED"
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "NATIVE_PIPELINE",
                    stage: .attemptFailed,
                    startedAt: attemptStartedAt,
                    endedAt: failedAt,
                    status: .failure,
                    failureReason: .inferenceFailed
                )
                await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "attempt_failed")
                guard !Task.isCancelled, activeRecognitionAttemptID == attemptID, selectedPhoto?.id == photo.id else { return }
                runtimeErrorMessage = error.localizedDescription
            }
        }
    }

    #if compiler(>=6.2)
    @MainActor
    private func runVisionSeedBoxPOC(photo: PhotoDraft, result: NativeRecognitionResult) async {
        let summary: String
        if #available(iOS 27.0, *) {
            summary = await VisionSeedBoxPOCRunner.run(photo: photo, result: result)
        } else {
            for stage in [
                RecognitionStage.visionAssetStatus,
                .visionAssetDownload,
                .visionQualityLevel,
                .visionSegmentation,
                .maskOutputReady,
                .maskRestore,
                .maskQualityGate
            ] {
                await RecognitionDiagnostics.recordSkipped(
                    context: result.timingContext,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC",
                    stage: stage,
                    reason: .runtimeUnavailable
                )
            }
            summary = "UNAVAILABLE_ON_CURRENT_SIMULATOR_OS"
        }
        guard !Task.isCancelled, selectedPhoto?.id == photo.id,
              recognitionResult?.timingContext.attemptID == result.timingContext.attemptID
        else { return }
        visionPOCSummary = summary
    }
    #endif

    private func recognitionStatusText(_ status: RecognitionStatus) -> String {
        switch status {
        case .ready: return "可分类"
        case .noFish: return "未检测到鱼"
        case .uncertain: return "检测置信度不足"
        case .multipleFish: return "检测到多条鱼"
        case .incompleteFish: return "鱼体靠近照片边缘"
        case .fishTooSmall: return "鱼体占画面过小"
        }
    }
}

private enum PhotoLoadError: Error {
    case emptyImage
}

@MainActor
private struct CameraImagePicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let started:TimeInterval?
    let onImagePicked: (Data) -> Void
    let onFailure: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        let coordinator=context.coordinator
        picker.showsCameraControls=false
        let host=UIHostingController(rootView:CameraSurface(started:started, shoot:{ [weak picker, weak coordinator] in
            guard let picker,let coordinator,!coordinator.busy else {return}
            coordinator.busy=true
            picker.takePicture()
        },cancel:{ [weak picker] in
            if let picker {picker.delegate?.imagePickerControllerDidCancel?(picker)}
        },flash:{ [weak picker] in
            guard let picker,UIImagePickerController.isFlashAvailable(for:picker.cameraDevice) else {return}
            picker.cameraFlashMode = picker.cameraFlashMode == .on ? .off : .on
        }))
        host.view.backgroundColor = .clear
        host.view.frame=picker.view.bounds
        host.view.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        coordinator.host=host
        picker.cameraOverlayView=host.view
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) { }

    static func dismantleUIViewController(_ uiViewController: UIImagePickerController, coordinator: Coordinator) {
        coordinator.stop()
        uiViewController.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let parent: CameraImagePicker
        var host:UIViewController?
        var busy=false
        private var reading: Task<Void, Never>?
        private var closed = false
        func stop() {
            closed = true
            reading?.cancel()
            reading = nil
        }

        init(parent: CameraImagePicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard !closed, reading == nil else { return }
            // Keep the open descriptor alive even if the picker unlinks its temporary URL.
            let handle = (info[.imageURL] as? URL).flatMap { try? FileHandle(forReadingFrom: $0) }
            let fallback = info[.originalImage] as? UIImage
            reading = Task { [weak self] in
                let data = await CameraCapture.shared.read(handle, fallback: fallback)
                guard let self, !self.closed, !Task.isCancelled, self.parent.isPresented else { return }
                self.closed = true
                if let data { self.parent.onImagePicked(data) }
                else { self.parent.onFailure("相机没有返回可用照片，请重试。") }
                self.parent.isPresented = false
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            stop()
            parent.isPresented = false
        }
    }
}

@MainActor
private enum RuntimePool {
    private static var pending: Task<NativeFishRecognitionRuntime, Error>?
    static func acquire() async throws -> NativeFishRecognitionRuntime {
        if let pending { return try await pending.value }
        let task = Task.detached(priority: .userInitiated) {
            try CatchMetrics.measure("RuntimeInit") { try NativeFishRecognitionRuntime() }
        }
        pending = task
        do { return try await task.value }
        catch { pending = nil; throw error }
    }
}

private actor CameraCapture {
    static let shared = CameraCapture()

    @MainActor static var available: Bool {
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        return permission != .denied && permission != .restricted
            && UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func read(_ handle: FileHandle?, fallback: UIImage?) -> Data? {
        defer { try? handle?.close() }
        return CatchMetrics.measure("CameraRead") {
            if let handle, let data = try? handle.readToEnd(), !data.isEmpty { return data }
            return fallback?.jpegData(compressionQuality: 0.96)
        }
    }
}

private actor PhotoPreparation {
    static let shared = PhotoPreparation()
    func prepare(_ data: Data) -> PhotoDraft? {
        guard !Task.isCancelled else { return nil }
        return CatchMetrics.measure("PreparePhoto") { PhotoDraft(data: data) }
    }
}
