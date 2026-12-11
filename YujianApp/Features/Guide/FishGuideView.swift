import SwiftUI
import YujianDomain

struct FishGuideView: View {
    @State private var species: [FishGuideSpecies] = []
    @State private var searchText = ""
    @State private var sourceNotice: String?
    @State private var loadError: String?
    @State private var isLoading = true

    private var filteredSpecies: [FishGuideSpecies] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return species }
        return species.filter {
            $0.name.localizedStandardContains(query) ||
                $0.id.localizedStandardContains(query) ||
                $0.category.localizedStandardContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && species.isEmpty {
                    ProgressView("正在读取鱼种目录…")
                } else if let loadError, species.isEmpty {
                    VStack(spacing: 14) {
                        ContentUnavailableView(
                            "鱼种目录无法读取",
                            systemImage: "fish",
                            description: Text(loadError)
                        )
                        Button("重新加载") {
                            Task { await loadSpecies() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppPalette.deepLake)
                    }
                } else if filteredSpecies.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List {
                        if let sourceNotice {
                            Label(sourceNotice, systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(AppPalette.mistBlueGray)
                                .listRowBackground(AppPalette.lakeWhite)
                        }

                        ForEach(filteredSpecies) { fish in
                            NavigationLink {
                                FishSpeciesDetailView(species: fish)
                            } label: {
                                FishSpeciesRow(species: fish)
                            }
                            .listRowBackground(AppPalette.lakeWhite)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(AppPalette.lakeWhite)
                    .refreshable { await loadSpecies() }
                }
            }
            .overlay {
                if isLoading && species.isEmpty {
                    ProgressView("正在读取鱼种目录…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .background(AppPalette.lakeWhite)
            .navigationTitle("鱼种目录")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索鱼种名称")
            .task { await loadSpecies() }
        }
    }

    @MainActor
    private func loadSpecies() async {
        isLoading = true
        defer { isLoading = false }

        if species.isEmpty {
            do {
                let document = try FishClassCatalog.load()
                species = try document.validatedClasses().map { FishGuideSpecies(offline: $0) }
                sourceNotice = "正在加载完整服务端目录；离线条目来自 15 类模型目录。"
            } catch {
                loadError = "当前版本的离线鱼种合同无法读取，请下拉重试。"
            }
        }

        do {
            let remoteSpecies = try await FishKnowledgeClient.shared.listSpecies()
            guard !remoteSpecies.isEmpty else {
                sourceNotice = "服务端暂未发布鱼种，当前显示离线模型目录。"
                return
            }
            species = remoteSpecies.map {
                FishGuideSpecies(remote: $0, baseURL: FishKnowledgeConfiguration.baseURL)
            }
            sourceNotice = nil
            loadError = nil
        } catch {
            if species.isEmpty {
                loadError = "服务端暂时无法访问，离线目录也未能读取。请检查网络后重试。"
            } else {
                sourceNotice = "当前显示 15 类离线模型鱼种；联网后下拉可加载完整目录。"
            }
        }
    }
}

private struct FishSpeciesRow: View {
    let species: FishGuideSpecies

    var body: some View {
        HStack(spacing: 14) {
            AsyncImage(url: species.coverURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "fish.fill")
                    .font(.title3)
                    .foregroundStyle(AppPalette.deepLake)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppPalette.deepLake.opacity(0.08))
            }
            .frame(width: 54, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(species.name)
                    .font(.headline)
                    .foregroundStyle(AppPalette.deepLake)
                Text(species.category)
                    .font(.caption)
                    .foregroundStyle(AppPalette.mistBlueGray)
                if let key = species.speciesKey {
                    Text(key)
                        .font(.caption2.monospaced())
                        .foregroundStyle(AppPalette.mistBlueGray)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
    }
}

private struct FishSpeciesDetailView: View {
    let species: FishGuideSpecies

    @State private var detail: RemoteFishSpeciesDetail?
    @State private var detailError: String?
    @State private var isLoadingDetail = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                AsyncImage(url: species.coverURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "fish.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(AppPalette.deepLake)
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .background(AppPalette.deepLake.opacity(0.07))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 24))

                VStack(alignment: .leading, spacing: 8) {
                    Text(species.name)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(AppPalette.deepLake)
                    Text(species.category)
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.mistBlueGray)
                    Text(species.summary)
                        .font(.body)
                        .foregroundStyle(AppPalette.deepLake)
                }

                Label(
                    species.speciesKey.map { "模型类别键 · \($0)" } ?? "服务端鱼种 ID · \(species.id)",
                    systemImage: "number"
                )
                .font(.subheadline.monospaced())
                .foregroundStyle(AppPalette.deepLake)

                if let detail {
                    remoteDetailSections(detail)
                } else if let detailError {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(detailError, systemImage: "wifi.slash")
                            .font(.footnote)
                            .foregroundStyle(AppPalette.mistBlueGray)
                        Button("重试在线详情") {
                            Task { await loadDetail() }
                        }
                        .buttonStyle(.bordered)
                        .tint(AppPalette.deepLake)
                    }
                } else if isLoadingDetail {
                    ProgressView("正在读取鱼种资料…")
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .background(AppPalette.lakeWhite)
        .navigationTitle("鱼种详情")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: species.id) { await loadDetail() }
        .refreshable { await loadDetail() }
    }

    @ViewBuilder
    private func remoteDetailSections(_ detail: RemoteFishSpeciesDetail) -> some View {
        if !detail.species.alias.isEmpty {
            textSection("别名", detail.species.alias.joined(separator: "、"))
        }
        if let scientificName = detail.species.scientificName {
            textSection("学名", scientificName)
        }
        if let family = detail.species.family { textSection("科", family) }
        if let genus = detail.species.genus { textSection("属", genus) }

        textListSection("外形特征", detail.profile.features)
        textListSection("栖息环境", detail.profile.habitat)
        if let bodyShape = detail.profile.bodyShape { textSection("体型", bodyShape) }
        if let food = detail.profile.food { textSection("食性", food) }
        textListSection("活动季节", detail.profile.season)

        if !detail.fishing.summary.isEmpty {
            textSection("垂钓建议", detail.fishing.summary)
        }
        if let waterLayer = detail.fishing.waterLayer { textSection("水层", waterLayer) }
        textListSection("常用饵料", detail.fishing.bait)
        textListSection("常用钓法", detail.fishing.method)

        if !detail.gallery.images.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("图库")
                    .font(.headline)
                    .foregroundStyle(AppPalette.deepLake)
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(detail.gallery.images) { image in
                            AsyncImage(url: resolvedMediaURL(image.url)) { phase in
                                if let loadedImage = phase.image {
                                    loadedImage.resizable().scaledToFill()
                                } else {
                                    Image(systemName: "photo")
                                        .foregroundStyle(AppPalette.mistBlueGray)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background(AppPalette.deepLake.opacity(0.06))
                                }
                            }
                            .frame(width: 210, height: 145)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .accessibilityLabel(image.title ?? "鱼种图库照片")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        if !detail.videos.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("相关视频")
                    .font(.headline)
                    .foregroundStyle(AppPalette.deepLake)
                ForEach(detail.videos) { video in
                    if let url = URL(string: video.videoURL), url.scheme == "https" {
                        Link(video.title, destination: url)
                            .font(.body)
                    }
                }
            }
        }
        if !detail.similarity.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("相似鱼种")
                    .font(.headline)
                    .foregroundStyle(AppPalette.deepLake)
                ForEach(detail.similarity) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.similarSpeciesNameCN)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppPalette.deepLake)
                        Text(item.difference)
                            .font(.caption)
                            .foregroundStyle(AppPalette.mistBlueGray)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func textSection(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppPalette.mistBlueGray)
            Text(value)
                .font(.body)
                .foregroundStyle(AppPalette.deepLake)
        }
    }

    @ViewBuilder
    private func textListSection(_ title: String, _ values: [String]) -> some View {
        if !values.isEmpty {
            textSection(title, values.joined(separator: "、"))
        }
    }

    private func resolvedMediaURL(_ value: String) -> URL? {
        guard let url = URL(string: value, relativeTo: FishKnowledgeConfiguration.baseURL)?.absoluteURL,
              url.scheme?.lowercased() == "https"
        else {
            return nil
        }
        return url
    }

    @MainActor
    private func loadDetail() async {
        guard species.isRemote else { return }
        isLoadingDetail = true
        detailError = nil
        defer { isLoadingDetail = false }
        do {
            detail = try await FishKnowledgeClient.shared.detail(for: species.id)
        } catch {
            detailError = "在线详情暂不可用，仍可查看目录中的名称和简介。"
        }
    }
}
