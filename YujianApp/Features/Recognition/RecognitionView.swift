import PhotosUI
import SwiftUI
import UIKit
import YujianDomain

struct RecognitionView: View {
    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedPhoto: PhotoDraft?
    @State private var photoLoadAttemptID: UUID?
    @State private var isLoadingPhoto = false
    @State private var showCamera = false
    @State private var showCameraUnavailable = false
    @State private var showCatchForm = false
    @State private var errorMessage: String?
    @State private var runtimeErrorMessage: String?
    @State private var isRunningModelPreview = false
    @State private var modelPreview: NativeRecognitionPreviewResult?
    @State private var recognitionRuntime: NativeFishRecognitionRuntime?
    @State private var activePreviewAttemptID: UUID?
    @State private var previewTask: Task<Void, Never>?
    @State private var recordedPreviewFrames: Set<UUID> = []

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
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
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

                    VStack(alignment: .leading, spacing: 8) {
                        Text("正式识别尚未开放")
                            .font(.headline)
                            .foregroundStyle(AppPalette.deepLake)
                        Text("目前可以手动选择鱼种并保存鱼获。开发构建中的模型联调输出仍等待来源对照。")
                            .font(.subheadline)
                            .foregroundStyle(AppPalette.mistBlueGray)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))

                    #if DEBUG
                    if let selectedPhoto {
                        modelPreviewControls(for: selectedPhoto)
                    }
                    if isRunningModelPreview {
                        ProgressView("正在运行本地模型…")
                            .frame(maxWidth: .infinity)
                    }
                    if let modelPreview {
                        modelPreviewCard(modelPreview)
                    }
                    #endif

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
            .onChange(of: selectedItem) { _, item in
                guard let item else { return }
                cancelModelPreview()
                let startedAt = Date()
                let loadAttemptID = UUID()
                photoLoadAttemptID = loadAttemptID
                Task { await loadPhoto(from: item, loadAttemptID: loadAttemptID, startedAt: startedAt) }
            }
            .sheet(isPresented: $showCamera) {
                CameraImagePicker(
                    isPresented: $showCamera,
                    onImagePicked: { data in
                        acceptPhoto(data, pickerStartedAt: Date())
                    },
                    onFailure: { errorMessage = $0 }
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showCatchForm) {
                if let selectedPhoto {
                    CatchComposerView(photo: selectedPhoto)
                }
            }
            .alert("相机不可用", isPresented: $showCameraUnavailable) {
                Button("知道了", role: .cancel) { }
            } message: {
                Text("请在支持相机的 iPhone 上拍摄，或从相册选择照片。")
            }
            .alert("无法读取照片", isPresented: errorAlertPresented) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "请重试。")
            }
            #if DEBUG
            .alert("模型联调失败", isPresented: runtimeErrorAlertPresented) {
                Button("知道了", role: .cancel) { runtimeErrorMessage = nil }
            } message: {
                Text(runtimeErrorMessage ?? "请重试。")
            }
            #endif
            .onDisappear(perform: cancelModelPreview)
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
            PhotoPreview(data: photo.data)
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
    private func loadPhoto(from item: PhotosPickerItem, loadAttemptID: UUID, startedAt: Date) async {
        isLoadingPhoto = true
        defer {
            if photoLoadAttemptID == loadAttemptID {
                isLoadingPhoto = false
                photoLoadAttemptID = nil
            }
        }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw PhotoLoadError.emptyImage
            }
            guard photoLoadAttemptID == loadAttemptID else { return }
            acceptPhoto(data, pickerStartedAt: startedAt)
        } catch {
            if photoLoadAttemptID == loadAttemptID {
                errorMessage = "无法读取所选照片。请选择另一张图片后重试。"
            }
        }
    }

    private func acceptPhoto(_ data: Data, pickerStartedAt: Date = Date()) {
        cancelModelPreview()
        let preparationAttemptID = UUID()
        photoLoadAttemptID = preparationAttemptID
        isLoadingPhoto = true
        Task {
            let photo = await Task.detached(priority: .utility) {
                PhotoDraft(data: data)
            }.value
            guard photoLoadAttemptID == preparationAttemptID else { return }
            let preparedAt = Date()
            selectedPhoto = photo
            photoLoadAttemptID = nil
            isLoadingPhoto = false
            modelPreview = nil
            runtimeErrorMessage = nil
            let context = RecognitionTimingContext(
                sessionID: photo.id,
                attemptID: photo.id,
                imageID: photo.id.uuidString,
                photoSHA256: photo.imageSHA256
            )
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "IMAGE_INGESTION",
                stage: .imagePicker,
                startedAt: pickerStartedAt,
                endedAt: preparedAt
            )
        }
    }

    private func cancelModelPreview() {
        previewTask?.cancel()
        previewTask = nil
        activePreviewAttemptID = nil
        isRunningModelPreview = false
    }

    #if DEBUG
    private func modelPreviewControls(for photo: PhotoDraft) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("开发模型联调")
                .font(.headline)
                .foregroundStyle(AppPalette.deepLake)
            Text("实验输出尚未完成 Android 张量对照和 iPhone 验收，不会作为正式识别结果或写入鱼获。")
                .font(.subheadline)
                .foregroundStyle(AppPalette.mistBlueGray)
            Button {
                startModelPreview(for: photo)
            } label: {
                Label("运行本地检测与分类模型", systemImage: "cpu")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isRunningModelPreview)
            .accessibilityIdentifier("run-model-preview")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
    }

    private func modelPreviewCard(_ result: NativeRecognitionPreviewResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("实验输出 · 不可作为正式识别")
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
                ForEach(result.predictions) { prediction in
                    HStack {
                        Text("Top \(prediction.classIndex + 1) · \(prediction.commonNameZh)")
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
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityIdentifier("model-preview-result")
        .onAppear {
            guard recordedPreviewFrames.insert(result.timingContext.attemptID).inserted else { return }
            Task {
                await RecognitionDiagnostics.record(
                    context: result.timingContext,
                    modelVersion: "\(result.detectorModelVersion)+\(result.classifierModelVersion)",
                    stage: .resultFirstFrame,
                    startedAt: result.completedAt,
                    endedAt: Date()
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

    private func startModelPreview(for photo: PhotoDraft) {
        cancelModelPreview()
        let attemptID = UUID()
        activePreviewAttemptID = attemptID
        previewTask = Task { await runModelPreview(for: photo, attemptID: attemptID) }
    }

    private func runModelPreview(for photo: PhotoDraft, attemptID: UUID) async {
        guard activePreviewAttemptID == attemptID else { return }
        isRunningModelPreview = true
        modelPreview = nil
        let timingContext = RecognitionTimingContext(
            sessionID: photo.id,
            attemptID: attemptID,
            imageID: photo.id.uuidString,
            photoSHA256: photo.imageSHA256
        )
        defer {
            if activePreviewAttemptID == attemptID {
                isRunningModelPreview = false
                previewTask = nil
                activePreviewAttemptID = nil
            }
        }
        do {
            if recognitionRuntime == nil {
                recognitionRuntime = try await Task.detached(priority: .userInitiated) {
                    try NativeFishRecognitionRuntime()
                }.value
            }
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
            guard let recognitionRuntime else { return }
            let result = try await recognitionRuntime.recognize(attempt: attempt)
            guard !Task.isCancelled,
                  activePreviewAttemptID == attemptID,
                  selectedPhoto?.id == photo.id
            else {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "NATIVE_PIPELINE",
                    stage: .resultFirstFrame,
                    startedAt: result.completedAt,
                    endedAt: Date(),
                    status: .cancelled,
                    failureReason: .userCancelled
                )
                return
            }
            modelPreview = result
        } catch {
            if Task.isCancelled || error is CancellationError {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "NATIVE_PIPELINE",
                    stage: .resultFirstFrame,
                    startedAt: Date(),
                    endedAt: Date(),
                    status: .cancelled,
                    failureReason: .userCancelled
                )
            } else if activePreviewAttemptID == attemptID, selectedPhoto?.id == photo.id {
                runtimeErrorMessage = error.localizedDescription
            }
        }
    }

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
    #endif
}

private enum PhotoLoadError: Error {
    case emptyImage
}

@MainActor
private struct CameraImagePicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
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
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) { }

    @MainActor
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let parent: CameraImagePicker

        init(parent: CameraImagePicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            defer { parent.isPresented = false }

            if let imageURL = info[.imageURL] as? URL,
               let originalData = try? Data(contentsOf: imageURL) {
                parent.onImagePicked(originalData)
                return
            }

            if let image = info[.originalImage] as? UIImage,
               let jpegData = image.jpegData(compressionQuality: 0.96) {
                parent.onImagePicked(jpegData)
                return
            }

            parent.onFailure("相机没有返回可用照片，请重试。")
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.isPresented = false
        }
    }
}

struct PhotoPreview: View {
    let data: Data

    var body: some View {
        Group {
            if let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ContentUnavailableView("图片无法预览", systemImage: "photo")
            }
        }
        .background(AppPalette.deepLake.opacity(0.04))
    }
}
