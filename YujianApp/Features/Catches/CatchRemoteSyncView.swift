import SwiftData
import SwiftUI
import UIKit

struct CatchRemoteSyncView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @AppStorage("yujian.account.username") private var savedUsername = ""

    let record: SavedFishCatch

    @State private var username = ""
    @State private var password = ""
    @State private var nickname = ""
    @State private var isRegistrationMode = false
    @State private var accessToken: String?
    @State private var remoteSpecies: [RemoteFishSpecies] = []
    @State private var selectedSpeciesID = ""
    @State private var isLoadingSpecies = false
    @State private var isWorking = false
    @State private var operationLabel = "正在处理…"
    @State private var notice: String?
    @State private var errorMessage: String?
    @State private var showSuccess = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                serverSpeciesSection

                Section("本次上传") {
                    Text("本机鱼种：\(record.speciesName)")
                    Text("记录照片、钓获时间及已填写的尺寸、地点和故事会发送到登录账号。")
                        .font(.footnote)
                        .foregroundStyle(AppPalette.mistBlueGray)
                    if record.serverCatchID != nil {
                        Label("此记录已与服务端回读记录关联。", systemImage: "checkmark.icloud.fill")
                            .foregroundStyle(AppPalette.deepLake)
                    } else if !hasLocalPhoto {
                        Label("此记录没有可上传的本地照片。", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    } else {
                        Text("只有点击“同步”后才会上传。鱼获会先保留在本机。")
                            .font(.footnote)
                            .foregroundStyle(AppPalette.mistBlueGray)
                    }
                }

                if isLoadingSpecies || isWorking {
                    Section {
                        ProgressView(isWorking ? operationLabel : "正在读取服务端鱼种…")
                            .frame(maxWidth: .infinity)
                    }
                }

                if let notice {
                    Section {
                        Label(notice, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(AppPalette.mistBlueGray)
                    }
                }
            }
            .navigationTitle("同步鱼获")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .disabled(isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("同步") { Task { await syncCatch() } }
                        .disabled(!canSync)
                        .accessibilityIdentifier("sync-catch")
                }
            }
            .task { await restoreSessionAndLoadSpecies() }
            .task(id: record.imageFileName) {
                let file = record.imageFileName
                let available = await Task.detached {
                    guard let url = CatchPhotoStorage.fileURL(for: file) else { return false }
                    return FileManager.default.fileExists(atPath: url.path)
                }.value
                if !Task.isCancelled { hasLocalPhoto = available }
            }
            .alert("同步未完成", isPresented: errorAlertPresented) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "请检查网络和账号状态后重试。")
            }
            .alert("鱼获已同步", isPresented: $showSuccess) {
                Button("完成") { dismiss() }
            } message: {
                Text("服务端记录已保存并回读，本机已保存服务端鱼获 ID。")
            }
        }
    }

    private var accountSection: some View {
        Section("服务端账号") {
            if accessToken != nil {
                Label(savedUsername.isEmpty ? "已登录" : "已登录：\(savedUsername)", systemImage: "person.crop.circle.badge.checkmark")
                    .foregroundStyle(AppPalette.deepLake)
                Button("退出登录", role: .destructive) {
                    logout()
                }
                .disabled(isWorking)
            } else {
                TextField("用户名", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("sync-username")
                SecureField("密码", text: $password)
                    .textContentType(.password)
                    .accessibilityIdentifier("sync-password")
                if isRegistrationMode {
                    TextField("昵称", text: $nickname)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("sync-nickname")
                    Button("注册并登录") { Task { await registerAndLogin() } }
                        .disabled(!canSubmitRegistration)
                        .accessibilityIdentifier("sync-register")
                    Button("已有账号，改为登录") { isRegistrationMode = false }
                        .font(.footnote)
                } else {
                    Button("登录") { Task { await login() } }
                        .disabled(username.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 || password.isEmpty || isWorking)
                        .accessibilityIdentifier("sync-login")
                    Button("没有账号？注册") { isRegistrationMode = true }
                        .font(.footnote)
                }
            }
        }
    }

    private var serverSpeciesSection: some View {
        Section("映射到服务端鱼种") {
            if isLoadingSpecies && remoteSpecies.isEmpty {
                ProgressView("正在读取已发布鱼种…")
            } else if remoteSpecies.isEmpty {
                Text("无法读取服务端鱼种目录。连接恢复后可关闭此页并重试。")
                    .font(.footnote)
                    .foregroundStyle(AppPalette.mistBlueGray)
                Button("重试读取目录") { Task { await loadRemoteSpecies() } }
                    .disabled(isLoadingSpecies || isWorking)
            } else {
                Picker("服务端鱼种", selection: $selectedSpeciesID) {
                    Text("请选择").tag("")
                    ForEach(remoteSpecies, id: \.id) { item in
                        Text(item.nameCN).tag(item.id)
                    }
                }
                .accessibilityIdentifier("sync-server-species-picker")
                Text("本地模型类别键与服务端鱼种 ID 独立保存，请确认名称后再同步。")
                    .font(.caption)
                    .foregroundStyle(AppPalette.mistBlueGray)
            }
        }
    }

    @State private var hasLocalPhoto = false

    private var canSync: Bool {
        accessToken != nil && !selectedSpeciesID.isEmpty && hasLocalPhoto && record.serverCatchID == nil && !isWorking
    }

    private var canSubmitRegistration: Bool {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedUsernameCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return (3...32).contains(user.count) &&
            user.unicodeScalars.allSatisfy(allowedUsernameCharacters.contains) &&
            (6...72).contains(password.utf8.count) &&
            (1...20).contains(name.count) && !isWorking
    }

    private var errorAlertPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    @MainActor
    private func restoreSessionAndLoadSpecies() async {
        username = savedUsername
        do {
            accessToken = try AccountTokenKeychain.load()
        } catch {
            errorMessage = "无法读取安全登录凭据。请退出页面后重试。"
        }
        await loadRemoteSpecies()
    }

    @MainActor
    private func loadRemoteSpecies() async {
        isLoadingSpecies = true
        defer { isLoadingSpecies = false }
        do {
            remoteSpecies = try await FishKnowledgeClient.shared.listSpecies()
            if selectedSpeciesID.isEmpty {
                selectedSpeciesID = remoteSpecies.first(where: { $0.nameCN == record.speciesName })?.id
                    ?? ""
            }
        } catch {
            notice = "在线鱼种目录暂不可用，未对本地类别键自动猜测服务端 ID。"
        }
    }

    @MainActor
    private func login() async {
        let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedUsername.count >= 3, !password.isEmpty else { return }
        isWorking = true
        operationLabel = "正在登录…"
        defer { isWorking = false }
        do {
            let response = try await YujianAccountAPI.shared.login(username: normalizedUsername, password: password)
            try storeSession(response, username: normalizedUsername)
            notice = "登录凭据保存在 iOS Keychain。点击同步后才会上传本条鱼获。"
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    @MainActor
    private func registerAndLogin() async {
        let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSubmitRegistration else { return }
        isWorking = true
        operationLabel = "正在注册并登录…"
        defer { isWorking = false }
        do {
            _ = try await YujianAccountAPI.shared.register(
                username: normalizedUsername,
                password: password,
                nickname: normalizedNickname
            )
            let response = try await YujianAccountAPI.shared.login(
                username: normalizedUsername,
                password: password
            )
            try storeSession(response, username: normalizedUsername)
            isRegistrationMode = false
            notice = "账号已创建并登录。点击同步后才会上传本条鱼获。"
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    @MainActor
    private func storeSession(_ response: YujianLoginResponse, username: String) throws {
        guard !response.accessToken.isEmpty else { throw YujianAPIError.invalidResponse }
        try AccountTokenKeychain.save(response.accessToken)
        accessToken = response.accessToken
        savedUsername = username
        self.username = username
        password = ""
    }

    @MainActor
    private func logout() {
        do {
            try AccountTokenKeychain.delete()
            accessToken = nil
            savedUsername = ""
            password = ""
            notice = "已退出登录；本机鱼获记录和照片未删除。"
        } catch {
            errorMessage = "无法删除安全登录凭据。请稍后重试。"
        }
    }

    @MainActor
    private func syncCatch() async {
        guard let accessToken,
              let species = remoteSpecies.first(where: { $0.id == selectedSpeciesID }),
              let imageURL = CatchPhotoStorage.fileURL(for: record.imageFileName)
        else {
            errorMessage = "请登录、选择服务端鱼种并确认本机照片可用。"
            return
        }

        isWorking = true
        operationLabel = "正在上传并回读…"
        notice = nil
        defer { isWorking = false }

        let owner = savedUsername
        let id = record.clientRecordID
        let digest = record.imageSHA256
        let revision = record.savedAt
        let key = record.speciesKey
        let file = record.imageFileName
        func current(_ context: ModelContext) throws -> SavedFishCatch {
            guard !Task.isCancelled, !owner.isEmpty, savedUsername == owner,
                  self.accessToken == accessToken, try AccountTokenKeychain.load() == accessToken,
                  let row = try SavedFishCatch.lookup(id, in: context),
                  row.savedAt == revision, row.imageSHA256 == digest, row.imageFileName == file,
                  row.speciesKey == key, row.serverCatchID == nil else { throw CancellationError() }
            return row
        }
        var serverRecord: RemoteCatchRecord?
        do {
            let jpeg = try await Task.detached(priority: .utility) {
                guard let digest else { throw YujianAPIError.invalidLocalPhoto }
                let photoData = try CatchPhotoStorage.verify(imageURL, digest: digest)
                guard let image = UIImage(data: photoData),
                      let jpeg = image.jpegData(compressionQuality: 0.9)
                else { throw YujianAPIError.invalidLocalPhoto }
                return jpeg
            }.value
            let container = modelContext.container
            let source = ModelContext(container)
            let record = try current(source)
            let payload = CatchSyncPayload(
                clientRecordID: record.clientRecordID,
                confidence: record.confidence,
                modelVersion: record.modelVersion,
                capturedAt: record.capturedAt,
                lengthCentimeters: record.lengthCentimeters,
                weightKilograms: record.weightKilograms,
                location: record.location,
                story: record.story,
                imageJPEG: jpeg
            )
            let synced = try await YujianAccountAPI.shared.syncCatch(
                token: accessToken,
                payload: payload,
                species: species
            )
            serverRecord = synced

            let transaction = ModelContext(container)
            transaction.autosaveEnabled = false
            let target = try current(transaction)
            target.speciesID = synced.speciesID
            target.serverCatchID = synced.id
            try transaction.save()

            let check = ModelContext(container)
            guard let saved = try SavedFishCatch.lookup(id, in: check),
                  saved.speciesID == synced.speciesID,
                  saved.serverCatchID == synced.id,
                  saved.speciesKey == record.speciesKey,
                  saved.imageSHA256 == record.imageSHA256,
                  saved.confidence == record.confidence,
                  saved.modelVersion == record.modelVersion,
                  saved.capturedAt == record.capturedAt
            else {
                throw YujianAPIError.readbackMismatch
            }
            showSuccess = true
        } catch {
            if serverRecord != nil {
                errorMessage = "服务端已确认记录，但本机同步标记未能回读。再次重试会先按客户端记录 ID 核对服务端。"
            } else {
                errorMessage = error is CancellationError ? "账号或本地记录已改变，请重新确认。" : userMessage(for: error)
            }
        }
    }

    private func userMessage(for error: Error) -> String {
        if let apiError = error as? YujianAPIError { return apiError.userMessage }
        if error is URLError { return "无法安全连接服务端。请检查网络后重试。" }
        if error is DecodingError { return "服务端返回格式与当前 API 合同不一致，记录未标记同步完成。" }
        return "本地照片或存储不可用，鱼获仍保留在本机。"
    }
}
