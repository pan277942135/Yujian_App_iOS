import SwiftUI
import YujianDomain

struct FishGuideView: View {
    @State private var species: [ModelSpecies] = []
    @State private var loadError: String?
    @State private var searchText = ""

    private var filteredSpecies: [ModelSpecies] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return species }
        return species.filter {
            $0.commonNameZh.localizedStandardContains(query) ||
                $0.speciesKey.localizedStandardContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let loadError {
                    ContentUnavailableView(
                        "鱼种目录无法读取",
                        systemImage: "fish",
                        description: Text(loadError)
                    )
                } else {
                    if filteredSpecies.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                    } else {
                        List(filteredSpecies) { fish in
                            NavigationLink {
                                FishSpeciesDetailView(species: fish)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "fish.fill")
                                        .font(.title3)
                                        .foregroundStyle(AppPalette.deepLake)
                                        .frame(width: 42, height: 42)
                                        .background(AppPalette.deepLake.opacity(0.08), in: Circle())

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(fish.commonNameZh)
                                            .font(.headline)
                                            .foregroundStyle(AppPalette.deepLake)
                                        Text(fish.speciesKey)
                                            .font(.caption)
                                            .foregroundStyle(AppPalette.mistBlueGray)
                                    }

                                    Spacer()
                                }
                                .padding(.vertical, 5)
                            }
                            .listRowBackground(AppPalette.lakeWhite)
                        }
                        .scrollContentBackground(.hidden)
                        .background(AppPalette.lakeWhite)
                    }
                }
            }
            .navigationTitle("鱼种目录")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索鱼种名称")
            .task { loadSpecies() }
        }
    }

    private func loadSpecies() {
        do {
            let document = try FishClassCatalog.load()
            species = try document.validatedClasses()
        } catch {
            loadError = "当前版本的鱼种合同无法读取，请稍后重试。"
        }
    }
}

private struct FishSpeciesDetailView: View {
    let species: ModelSpecies

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "fish.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(AppPalette.deepLake)
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .background(AppPalette.deepLake.opacity(0.07), in: RoundedRectangle(cornerRadius: 24))

                VStack(alignment: .leading, spacing: 8) {
                    Text(species.commonNameZh)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(AppPalette.deepLake)
                    Text("渔获记录使用此稳定鱼种 ID。")
                        .font(.body)
                        .foregroundStyle(AppPalette.mistBlueGray)
                }

                Label("\(species.speciesKey)", systemImage: "number")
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
