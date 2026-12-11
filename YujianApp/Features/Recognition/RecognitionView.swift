import PhotosUI
import SwiftUI
import UIKit

struct RecognitionView: View {
    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedPhoto: PhotoDraft?
    @State private var isLoadingPhoto = false
    @State private var showCamera = false
    @State private var showCameraUnavailable = false
    @State private var showCatchForm = false
    @State private var errorMessage: String?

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
                        Text("自动识鱼暂不可用")
                            .font(.headline)
                            .foregroundStyle(AppPalette.deepLake)
                        Text("当前版本不会对照片生成鱼种预测。你可以先手动选择鱼种并保存鱼获。")
                            .font(.subheadline)
                            .foregroundStyle(AppPalette.mistBlueGray)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))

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
                Task { await loadPhoto(from: item) }
            }
            .sheet(isPresented: $showCamera) {
                CameraImagePicker(
                    isPresented: $showCamera,
                    onImagePicked: acceptPhoto,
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
    private func loadPhoto(from item: PhotosPickerItem) async {
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw PhotoLoadError.emptyImage
            }
            acceptPhoto(data)
        } catch {
            errorMessage = "无法读取所选照片。请选择另一张图片后重试。"
        }
    }

    private func acceptPhoto(_ data: Data) {
        selectedPhoto = PhotoDraft(data: data)
    }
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
