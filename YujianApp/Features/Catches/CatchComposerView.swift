import SwiftData
import SwiftUI
import YujianDomain

struct CatchComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let photo: PhotoDraft?

    @State private var species: [ModelSpecies] = []
    @State private var selectedSpeciesKey = ""
    @State private var capturedAt: Date
    @State private var lengthText = ""
    @State private var weightText = ""
    @State private var location = ""
    @State private var story = ""
    @State private var speciesLoadError: String?
    @State private var saveError: String?
    @State private var saveConfirmation: String?
    @State private var isSavingCatch = false

    init(photo: PhotoDraft?) {
        self.photo = photo
        _capturedAt = State(initialValue: photo?.capturedAt ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("鱼种") {
                    if let speciesLoadError {
                        Text(speciesLoadError)
                            .foregroundStyle(.red)
                    } else if species.isEmpty {
                        ProgressView("正在读取鱼种目录…")
                    } else {
                        Picker("手动选择鱼种", selection: $selectedSpeciesKey) {
                            ForEach(species) { item in
                                Text(item.commonNameZh).tag(item.speciesKey)
                            }
                        }
                        .accessibilityIdentifier("catch-species-picker")
                    }

                    Text("此项由你手动选择，不代表模型识别结果。")
                        .font(.caption)
                        .foregroundStyle(AppPalette.mistBlueGray)
                }

                Section("钓获信息") {
                    DatePicker("钓获时间", selection: $capturedAt, displayedComponents: [.date, .hourAndMinute])
                    TextField("长度（厘米，可选）", text: $lengthText)
                        .keyboardType(.decimalPad)
                    TextField("重量（千克，可选）", text: $weightText)
                        .keyboardType(.decimalPad)
                    TextField("地点（可选）", text: $location)
                        .textInputAutocapitalization(.never)
                    TextField("钓获故事（可选）", text: $story, axis: .vertical)
                        .lineLimit(3...6)
                }

                if let photo {
                    Section("鱼获照片") {
                        PhotoPreview(data: photo.data)
                            .frame(maxWidth: .infinity)
                            .frame(height: 250)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        Text("原图已准备在设备上保存")
                            .font(.caption)
                            .foregroundStyle(AppPalette.mistBlueGray)
                    }
                }

                Section {
                    Text("记录保存在本机，可在鱼获详情中查看。")
                        .font(.caption)
                        .foregroundStyle(AppPalette.mistBlueGray)
                }
            }
            .navigationTitle("记录鱼获")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await saveCatch() } }
                        .disabled(species.isEmpty || selectedSpeciesKey.isEmpty || isSavingCatch)
                        .accessibilityIdentifier("save-catch")
                }
            }
            .task { loadSpecies() }
            .alert("鱼获已保存", isPresented: confirmationAlertPresented) {
                Button("完成") { dismiss() }
            } message: {
                Text(saveConfirmation ?? "")
            }
            .alert("鱼获未能确认", isPresented: errorAlertPresented) {
                Button("知道了", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "请重试。")
            }
        }
    }

    private var confirmationAlertPresented: Binding<Bool> {
        Binding(
            get: { saveConfirmation != nil },
            set: { if !$0 { saveConfirmation = nil } }
        )
    }

    private var errorAlertPresented: Binding<Bool> {
        Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )
    }

    private func loadSpecies() {
        do {
            let document = try FishClassCatalog.load()
            species = try document.validatedClasses()
            if selectedSpeciesKey.isEmpty {
                selectedSpeciesKey = species.first?.speciesKey ?? ""
            }
        } catch {
            speciesLoadError = "鱼种目录暂时无法读取。关闭此页后重试。"
        }
    }

    @MainActor
    private func saveCatch() async {
        guard !isSavingCatch else { return }
        isSavingCatch = true
        defer { isSavingCatch = false }

        guard let selectedSpecies = species.first(where: { $0.speciesKey == selectedSpeciesKey }) else {
            saveError = "请选择有效鱼种。"
            return
        }

        let lengthResult = optionalMeasurement(lengthText)
        let weightResult = optionalMeasurement(weightText)
        guard lengthResult.isValid, weightResult.isValid else {
            saveError = "长度和重量必须为大于零的数字。"
            return
        }
        let length = lengthResult.value
        let weight = weightResult.value

        let clientRecordID = UUID().uuidString.lowercased()
        var photoFileName: String?
        var recordWasPersisted = false
        let timingContext = photo.map {
            RecognitionTimingContext(
                sessionID: $0.id,
                attemptID: UUID(),
                imageID: $0.id.uuidString,
                photoSHA256: $0.imageSHA256
            )
        }
        let saveStartedAt = Date()

        do {
            if let photo {
                photoFileName = try CatchPhotoStorage.save(photo.data, clientRecordID: clientRecordID)
            }

            let record = SavedFishCatch(
                clientRecordID: clientRecordID,
                speciesKey: selectedSpecies.speciesKey,
                speciesName: selectedSpecies.commonNameZh,
                confidence: 0,
                modelVersion: "MANUAL_ENTRY",
                capturedAt: capturedAt,
                lengthCentimeters: length,
                weightKilograms: weight,
                location: cleaned(location),
                story: cleaned(story),
                imageFileName: photoFileName,
                imageSHA256: photo?.imageSHA256,
                entrySource: "manual"
            )

            modelContext.insert(record)
            do {
                try modelContext.save()
            } catch {
                modelContext.delete(record)
                CatchPhotoStorage.remove(fileName: photoFileName)
                throw error
            }
            recordWasPersisted = true
            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "MANUAL_ENTRY",
                    stage: .catchSave,
                    startedAt: saveStartedAt,
                    endedAt: Date()
                )
            }
        } catch {
            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "MANUAL_ENTRY",
                    stage: .catchSave,
                    startedAt: saveStartedAt,
                    endedAt: Date(),
                    status: .failure,
                    failureReason: .storageFailed
                )
            }
            saveError = "保存失败。请检查设备存储空间后重试。\n\(error.localizedDescription)"
            if !recordWasPersisted {
                CatchPhotoStorage.remove(fileName: photoFileName)
            }
            return
        }

        let readbackStartedAt = Date()
        do {
            let savedRecords = try modelContext.fetch(FetchDescriptor<SavedFishCatch>())
            guard let savedRecord = savedRecords.first(where: { $0.clientRecordID == clientRecordID }),
                  savedRecord.speciesKey == selectedSpecies.speciesKey,
                  savedRecord.speciesID == nil,
                  savedRecord.speciesName == selectedSpecies.commonNameZh,
                  savedRecord.imageSHA256 == photo?.imageSHA256,
                  savedRecord.capturedAt == capturedAt,
                  savedRecord.lengthCentimeters == length,
                  savedRecord.weightKilograms == weight,
                  savedRecord.location == cleaned(location),
                  savedRecord.story == cleaned(story)
            else {
                if let timingContext {
                    await RecognitionDiagnostics.record(
                        context: timingContext,
                        modelVersion: "MANUAL_ENTRY",
                        stage: .catchReadback,
                        startedAt: readbackStartedAt,
                        endedAt: Date(),
                        status: .failure,
                        failureReason: .readbackMismatch
                    )
                }
                saveError = "记录已提交到本机存储，但回读校验未通过。请先检查鱼获列表。"
                return
            }

            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "MANUAL_ENTRY",
                    stage: .catchReadback,
                    startedAt: readbackStartedAt,
                    endedAt: Date()
                )
            }
            saveConfirmation = "已保存到本机，并完成鱼种、时间和照片标识回读。"
        } catch {
            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: "MANUAL_ENTRY",
                    stage: .catchReadback,
                    startedAt: readbackStartedAt,
                    endedAt: Date(),
                    status: .failure,
                    failureReason: .readbackMismatch
                )
            }
            saveError = "记录已提交到本机存储，但回读校验失败。请先检查鱼获列表。\n\(error.localizedDescription)"
        }
    }

    private func optionalMeasurement(_ text: String) -> (value: Double?, isValid: Bool) {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty else { return (nil, true) }
        guard let value = Double(normalized), value.isFinite, value > 0, value <= 1_000 else {
            return (nil, false)
        }
        return (value, true)
    }

    private func cleaned(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
