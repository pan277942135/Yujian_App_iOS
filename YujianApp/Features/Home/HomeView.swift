import SwiftData
import SwiftUI

struct HomeView: View {
    @Binding var selectedTab: AppTab
    @Query(sort: \SavedFishCatch.capturedAt, order: .reverse)
    private var catches: [SavedFishCatch]

    var body: some View {
        NavigationStack {
            ZStack {
                Image("MorningLakeMaster")
                    .resizable()
                    .scaledToFill()
                    .overlay {
                        LinearGradient(
                            colors: [
                                AppPalette.lakeWhite.opacity(0.82),
                                AppPalette.lakeWhite.opacity(0.18),
                                AppPalette.deepLake.opacity(0.12),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("渔见 AI")
                                .font(.system(size: 26, weight: .semibold, design: .serif))
                                .accessibilityIdentifier("home-brand-title")
                            Text("拍照收集每次渔获")
                                .font(.system(size: 12, weight: .medium))
                                .tracking(2)
                        }
                        .foregroundStyle(AppPalette.deepLake)

                        Spacer()

                        Button {
                            selectedTab = .catches
                        } label: {
                            Label("我的鱼获", systemImage: "book.closed")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .tint(AppPalette.deepLake)
                        .accessibilityIdentifier("open-catch-archive")
                    }

                    Spacer(minLength: 44)

                    VStack(alignment: .leading, spacing: 18) {
                        Text(catches.isEmpty ? "现在，轮到你\n记录第一条鱼。" : "把每次渔获\n留在湖畔。")
                            .font(.system(size: 38, weight: .medium, design: .serif))
                            .lineSpacing(5)
                            .foregroundStyle(AppPalette.deepLake)
                            .fixedSize(horizontal: false, vertical: true)

                        Rectangle()
                            .fill(AppPalette.warmGold)
                            .frame(width: 116, height: 3)

                        Text(catches.isEmpty ? "从一张照片开始，写下你的第一段钓鱼记忆。" : "已经记录 \(catches.count) 条鱼获。继续记录湖上的新故事。")
                            .font(.body)
                            .foregroundStyle(AppPalette.deepLake.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 56)

                    VStack(spacing: 14) {
                        Text("对准鱼获，拍一张")
                            .font(.headline)
                            .foregroundStyle(.white)

                        Button {
                            selectedTab = .recognition
                        } label: {
                            Image(systemName: "camera")
                                .font(.system(size: 31, weight: .regular))
                                .foregroundStyle(AppPalette.deepLake)
                                .frame(width: 88, height: 88)
                                .background(.white.opacity(0.96), in: Circle())
                                .overlay {
                                    Circle().stroke(AppPalette.warmGold, lineWidth: 2.5)
                                }
                                .shadow(color: .black.opacity(0.18), radius: 16, y: 7)
                        }
                        .accessibilityLabel("拍照识鱼")
                        .accessibilityIdentifier("open-recognition")

                        Button {
                            selectedTab = .guide
                        } label: {
                            Label("查看鱼种目录", systemImage: "fish")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.vertical, 8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 10)
                }
                .padding(.horizontal, 26)
                .padding(.top, 12)
                .padding(.bottom, 12)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}
