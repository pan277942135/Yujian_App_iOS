import SwiftData
import SwiftUI
import UIKit

struct CatchArchiveView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavedFishCatch.capturedAt, order: .reverse)
    private var catches: [SavedFishCatch]
    @State private var showComposer = false
    @State private var searchText = ""
    @State private var catchPendingDeletion: SavedFishCatch?
    @State private var deletionError: String?

    private var filteredCatches: [SavedFishCatch] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return catches }
        return catches.filter { record in
            record.speciesName.localizedStandardContains(query) ||
                record.speciesKey.localizedStandardContains(query) ||
                record.location?.localizedStandardContains(query) == true ||
                record.story?.localizedStandardContains(query) == true
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if catches.isEmpty {
                    ContentUnavailableView(
                        "还没有鱼获记录",
                        systemImage: "book.closed",
                        description: Text("拍下鱼获后可以记录鱼种、时间和钓获信息。")
                    )
                } else if filteredCatches.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List(filteredCatches) { record in
                        NavigationLink {
                            CatchDetailView(record: record)
                        } label: {
                            CatchArchiveRow(record: record)
                        }
                        .listRowBackground(AppPalette.lakeWhite)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                catchPendingDeletion = record
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(AppPalette.lakeWhite)
                }
            }
            .navigationTitle("我的鱼获")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "鱼种、地点或故事")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showComposer = true
                    } label: {
                        Label("新增记录", systemImage: "plus")
                    }
                    .accessibilityIdentifier("add-manual-catch")
                }
            }
            .sheet(isPresented: $showComposer) {
                CatchComposerView(photo: nil)
            }
            .confirmationDialog(
                "删除这条鱼获？",
                isPresented: deletionConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button("删除鱼获", role: .destructive) {
                    deletePendingCatch()
                }
                Button("取消", role: .cancel) {
                    catchPendingDeletion = nil
                }
            } message: {
                Text("此操作会从本机删除记录和关联照片，无法撤销。")
            }
            .alert("删除失败", isPresented: deletionErrorPresented) {
                Button("知道了", role: .cancel) { deletionError = nil }
            } message: {
                Text(deletionError ?? "鱼获记录暂时无法删除。")
            }
        }
    }

    private var deletionConfirmationPresented: Binding<Bool> {
        Binding(
            get: { catchPendingDeletion != nil },
            set: { if !$0 { catchPendingDeletion = nil } }
        )
    }

    private var deletionErrorPresented: Binding<Bool> {
        Binding(
            get: { deletionError != nil },
            set: { if !$0 { deletionError = nil } }
        )
    }

    private func deletePendingCatch() {
        guard let record = catchPendingDeletion else { return }
        modelContext.delete(record)
        do {
            try modelContext.save()
            CatchPhotoStorage.remove(fileName: record.imageFileName)
            catchPendingDeletion = nil
        } catch {
            modelContext.rollback()
            deletionError = "本机存储未确认删除。请检查存储空间后重试。"
        }
    }
}

private struct CatchArchiveRow: View {
    let record: SavedFishCatch

    var body: some View {
        HStack(spacing: 14) {
            CatchPhotoThumbnail(fileName: record.imageFileName)
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 5) {
                Text(record.speciesName)
                    .font(.headline)
                    .foregroundStyle(AppPalette.deepLake)
                Text(record.capturedAt.formatted(date: .abbreviated, time: .shortened))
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

struct CatchPhotoThumbnail: View {
    let fileName: String?

    var body: some View {
        Group {
            if let url = CatchPhotoStorage.fileURL(for: fileName),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    AppPalette.deepLake.opacity(0.08)
                    Image(systemName: "fish.fill")
                        .font(.title2)
                        .foregroundStyle(AppPalette.deepLake.opacity(0.7))
                }
            }
        }
        .background(AppPalette.deepLake.opacity(0.06))
    }
}
