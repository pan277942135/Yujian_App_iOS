import SwiftData
import SwiftUI
import UIKit

struct CatchArchiveView: View {
    @Query(sort: \SavedFishCatch.capturedAt, order: .reverse)
    private var catches: [SavedFishCatch]
    @State private var showComposer = false

    var body: some View {
        NavigationStack {
            Group {
                if catches.isEmpty {
                    ContentUnavailableView(
                        "还没有鱼获记录",
                        systemImage: "book.closed",
                        description: Text("拍下鱼获后可以记录鱼种、时间和钓获信息。")
                    )
                } else {
                    List(catches) { record in
                        NavigationLink {
                            CatchDetailView(record: record)
                        } label: {
                            CatchArchiveRow(record: record)
                        }
                        .listRowBackground(AppPalette.lakeWhite)
                    }
                    .scrollContentBackground(.hidden)
                    .background(AppPalette.lakeWhite)
                }
            }
            .navigationTitle("我的鱼获")
            .navigationBarTitleDisplayMode(.inline)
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
                Text("手动记录")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppPalette.warmGold)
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
