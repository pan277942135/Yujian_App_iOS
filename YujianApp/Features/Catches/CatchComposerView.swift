import SwiftData
import SwiftUI
import YujianDomain

struct CatchComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let photo: PhotoDraft?
    let recognition: NativeRecognitionResult?

    @State private var restored = false
    @State private var showOptions = false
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
    @State private var manualID = UUID().uuidString.lowercased()
    @AppStorage("yujian.lastVerifiedCatch") private var verifiedID = ""
    @State private var isSavingCatch = false
    @FocusState private var focusedField: InputField?

    private enum InputField: Hashable {
        case length
        case weight
        case location
        case story
    }

    init(photo: PhotoDraft?, recognition: NativeRecognitionResult? = nil) {
        self.photo = photo
        self.recognition = recognition
        _selectedSpeciesKey = State(initialValue: recognition?.predictions.first?.speciesKey ?? "")
        _capturedAt = State(initialValue: photo?.capturedAt ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("鱼种") {
                    if let prediction = recognition?.predictions.first {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("模型预测：\(prediction.commonNameZh)")
                                .font(.subheadline.weight(.semibold))
                            Text("Top 1 · \(prediction.commonNameZh)")
                                .font(.caption)
                                .accessibilityIdentifier("recognition-top-1")
                            Text(String(format: "置信度 %.1f%% · 类别索引 %d", prediction.confidence * 100, prediction.classIndex))
                                .font(.caption)
                                .foregroundStyle(AppPalette.mistBlueGray)
                            if let classifier = recognition?.classifierEvidence {
                                Text("输入 \(classifier.inputTensorShape) · 输出 \(classifier.outputTensorShape) · 15 logits")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AppPalette.mistBlueGray)
                                    .accessibilityIdentifier("classifier-tensor-contract")
                            }
                            Text("照片 SHA256 · \(recognition?.timingContext.photoSHA256 ?? "")")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppPalette.mistBlueGray)
                                .accessibilityIdentifier("recognition-result-photo-sha")
                            if selectedSpeciesKey != prediction.speciesKey,
                               let selected = species.first(where: { $0.speciesKey == selectedSpeciesKey }) {
                                Text("你已改为：\(selected.commonNameZh)。模型预测会单独保留。")
                                    .font(.caption)
                                    .foregroundStyle(AppPalette.deepLake)
                                    .accessibilityIdentifier("recognition-correction-status")
                            }
                        }
                    }
                    if let speciesLoadError {
                        Text(speciesLoadError)
                            .foregroundStyle(.red)
                    } else if species.isEmpty {
                        ProgressView("正在读取鱼种目录…")
                    } else {
                        DisclosureGroup(isExpanded: $showOptions) {
                            ForEach(species) { item in
                                Button {
                                    selectedSpeciesKey = item.speciesKey
                                    showOptions = false
                                } label: {
                                    HStack {
                                        Text(item.commonNameZh)
                                        Spacer()
                                        if selectedSpeciesKey == item.speciesKey {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(AppPalette.deepLake)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(item.commonNameZh)
                                .accessibilityIdentifier("catch-species-option-\(item.speciesKey)")
                            }
                        } label: {
                            Text(species.first { $0.speciesKey == selectedSpeciesKey }?.commonNameZh ?? "选择鱼种")
                                .accessibilityIdentifier("catch-species-picker")
                        }
                    }

                    Text(recognition?.predictions.first == nil
                         ? "此项由你手动选择，不代表模型识别结果。"
                         : "最终鱼种按你的确认保存，模型原始预测和置信度会单独保留。")
                        .font(.caption)
                        .foregroundStyle(AppPalette.mistBlueGray)
                }

                Section("钓获信息") {
                    DatePicker("钓获时间", selection: $capturedAt, displayedComponents: [.date, .hourAndMinute])
                    TextField("长度（厘米，可选）", text: $lengthText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .length)
                        .accessibilityIdentifier("catch-length")
                    TextField("重量（千克，可选）", text: $weightText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .weight)
                        .accessibilityIdentifier("catch-weight")
                    TextField("地点（可选）", text: $location)
                        .textInputAutocapitalization(.never)
                        .focused($focusedField, equals: .location)
                        .accessibilityIdentifier("catch-location")
                    TextField("钓获故事（可选）", text: $story, axis: .vertical)
                        .lineLimit(3...6)
                        .focused($focusedField, equals: .story)
                        .accessibilityIdentifier("catch-story")
                }

                if let photo {
                    Section("鱼获照片") {
                        CatchImage(data: photo.data, digest: photo.imageSHA256)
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
            .disabled(isSavingCatch)
            .interactiveDismissDisabled(isSavingCatch)
            .navigationTitle("记录鱼获")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(isSavingCatch)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await saveCatch() } }
                        .disabled(species.isEmpty || selectedSpeciesKey.isEmpty || isSavingCatch)
                        .accessibilityIdentifier("save-catch")
                }
                ToolbarItem(placement: .keyboard) {
                    HStack {
                        Spacer(minLength: 0)
                        if focusedField != .story {
                            Button("下一项", action: focusNextInput)
                                .accessibilityIdentifier("catch-focus-next")
                        }
                        Button("完成") { focusedField = nil }
                            .accessibilityIdentifier("catch-focus-done")
                    }
                }
            }
            .task {
                if !restored {
                    do {
                        if let recognition {
                            let id = recognition.timingContext.attemptID.uuidString.lowercased()
                            let context = ModelContext(modelContext.container)
                            if let prior = try SavedFishCatch.lookup(id, in: context) {
                                guard prior.imageSHA256 == photo?.imageSHA256, prior.entrySource == "recognition_candidate"
                                else { throw CocoaError(.fileReadCorruptFile) }
                                selectedSpeciesKey = prior.speciesKey
                                capturedAt = prior.capturedAt
                                lengthText = prior.lengthCentimeters.map { String($0) } ?? ""
                                weightText = prior.weightKilograms.map { String($0) } ?? ""
                                story = prior.story ?? ""
                                location = prior.location ?? ""
                            }
                        }
                        restored = true
                    } catch {
                        speciesLoadError = "无法核实本次记录。请关闭后重试。"
                        return
                    }
                }
                loadSpecies()
                if let recognition {
                    let startedAt = RecognitionTimepoint.now
                    await RecognitionDiagnostics.record(
                        context: recognition.timingContext,
                        modelVersion: recognitionModelVersion(recognition),
                        stage: .resultFormReady,
                        startedAt: startedAt,
                        endedAt: RecognitionTimepoint.now
                    )
                    await RecognitionDiagnostics.record(
                        context: recognition.timingContext,
                        modelVersion: recognitionModelVersion(recognition),
                        stage: .resultFormInteractive,
                        startedAt: startedAt,
                        endedAt: RecognitionTimepoint.now
                    )
                    await RecognitionDiagnostics.recordMemory(
                        context: recognition.timingContext,
                        phase: "result_form_interactive"
                    )
                }
            }
            .onChange(of: selectedSpeciesKey) { _, selectedKey in
                guard let recognition,
                      let prediction = recognition.predictions.first,
                      selectedKey != prediction.speciesKey
                else { return }
                let changedAt = RecognitionTimepoint.now
                Task {
                    await RecognitionDiagnostics.record(
                        context: recognition.timingContext,
                        modelVersion: recognitionModelVersion(recognition),
                        stage: .resultSpeciesCorrected,
                        startedAt: changedAt,
                        endedAt: RecognitionTimepoint.now
                    )
                }
            }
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

    private func focusNextInput() {
        switch focusedField {
        case .length: focusedField = .weight
        case .weight: focusedField = .location
        case .location: focusedField = .story
        case .story, .none: focusedField = nil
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

        let clientRecordID = recognition?.timingContext.attemptID.uuidString.lowercased()
            ?? manualID
        let modelVersion = recognition.map(recognitionModelVersion) ?? "MANUAL_ENTRY"
        let photoFileName = photo == nil ? nil : clientRecordID + ".image"
        let timingContext = recognition?.timingContext ?? photo.map {
            RecognitionTimingContext(
                sessionID: $0.id,
                attemptID: UUID(),
                imageID: $0.id.uuidString,
                photoSHA256: $0.imageSHA256
            )
        }
        let saveStartedAt = RecognitionTimepoint.now

        let prediction = recognition?.predictions.first
        let input = CatchSubmission(
            clientRecordID: clientRecordID,
            speciesKey: selectedSpecies.speciesKey,
            speciesName: selectedSpecies.commonNameZh,
            confidence: Double(prediction?.confidence ?? 0),
            modelVersion: recognition.map {
                "\($0.detectorModelVersion)+\($0.classifierModelVersion)"
            } ?? "MANUAL_ENTRY",
            predictedSpeciesKey: prediction?.speciesKey,
            predictedSpeciesName: prediction?.commonNameZh,
            predictedConfidence: prediction.map { Double($0.confidence) },
            predictedClassIndex: prediction?.classIndex,
            capturedAt: capturedAt,
            lengthCentimeters: length,
            weightKilograms: weight,
            location: cleaned(location),
            story: cleaned(story),
            imageFileName: photoFileName,
            imageSHA256: photo?.imageSHA256,
            entrySource: prediction == nil ? "manual" : "recognition_candidate"
        )

        let container = modelContext.container
        let receipt: (submitted: CatchSubmission, reused: Bool)
        do {
            receipt = try await CatchWriter.shared.commit(input, bytes: photo?.data, contour: recognition?.contour, in: container)
            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: modelVersion,
                    stage: .catchSave,
                    startedAt: saveStartedAt,
                    endedAt: RecognitionTimepoint.now
                )
            }
        } catch {
            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: modelVersion,
                    stage: .catchSave,
                    startedAt: saveStartedAt,
                    endedAt: RecognitionTimepoint.now,
                    status: .failure,
                    failureReason: .storageFailed
                )
            }
            if (error as? CocoaError)?.code == .fileWriteFileExists {
                saveError = "本次记录已存在且内容不同。请在手账中核对，原记录未被覆盖。"
                return
            }
            saveError = "保存失败。请检查设备存储空间后重试。\n\(error.localizedDescription)"
            return
        }

        let readbackStartedAt = RecognitionTimepoint.now
        do {
            let savedRecord = try await CatchWriter.shared.readback(receipt.submitted, in: container)
            if let intent = recognition?.contour, intent.transfer() {
                Task.detached(priority: .utility) {
                    guard let mask = await intent.work.value else { return }
                    do {
                        try await CatchWriter.shared.enroll(mask, intent: intent, saved: savedRecord, in: container)
                    } catch {
                        // Optional enrichment cannot change a verified save into a failure.
                        await CatchWriter.shared.reportContourFailure()
                    }
                }
            }
            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: modelVersion,
                    stage: .catchReadback,
                    startedAt: readbackStartedAt,
                    endedAt: RecognitionTimepoint.now
                )
                if let recognition {
                    RecognitionDiagnostics.recordCatchReadback(
                        context: timingContext,
                        savedSpeciesKey: savedRecord.speciesKey,
                        savedSpeciesName: savedRecord.speciesName,
                        predictedSpeciesKey: savedRecord.predictedSpeciesKey,
                        predictedSpeciesName: savedRecord.predictedSpeciesName,
                        predictedConfidence: savedRecord.predictedConfidence,
                        predictedClassIndex: savedRecord.predictedClassIndex,
                        capturedAt: savedRecord.capturedAt,
                        lengthCentimeters: savedRecord.lengthCentimeters,
                        weightKilograms: savedRecord.weightKilograms,
                        hasLocation: savedRecord.location != nil,
                        hasStory: savedRecord.story != nil,
                        storedPhotoSHA256: savedRecord.imageSHA256
                    )
                    await RecognitionDiagnostics.recordMemory(
                        context: recognition.timingContext,
                        phase: "catch_readback_confirmed"
                    )
                }
            }
            verifiedID = savedRecord.clientRecordID
            if receipt.reused {
                saveConfirmation = "已回读原记录（\(savedRecord.speciesName)），不会重复创建。本次填写未覆盖原记录。"
            } else {
                saveConfirmation = "已保存到本机，并完成鱼种、时间和照片标识回读。"
            }
            if let timingContext {
                let completedAt = RecognitionTimepoint.now
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: modelVersion,
                    stage: .attemptComplete,
                    startedAt: completedAt,
                    endedAt: RecognitionTimepoint.now
                )
            }
        } catch {
            if let timingContext {
                await RecognitionDiagnostics.record(
                    context: timingContext,
                    modelVersion: modelVersion,
                    stage: .catchReadback,
                    startedAt: readbackStartedAt,
                    endedAt: RecognitionTimepoint.now,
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

    private func recognitionModelVersion(_ result: NativeRecognitionResult) -> String {
        "\(result.detectorModelVersion)+\(result.classifierModelVersion)"
    }
}
