import SwiftData
import SwiftUI
import YujianDomain

struct CatchComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let photo: PhotoDraft?
    let recognition: NativeRecognitionResult?
    let maskOverlayData: Data?
    let visionPOCSummary: String?
    let isRunningVisionPOC: Bool
    let hasRunVisionPOC: Bool
    let onRunVisionMaskDiagnostics: (@MainActor () async -> Void)?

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
    @State private var activeSheet: ActiveSheet?
    @FocusState private var focusedField: InputField?

    private enum ActiveSheet: String, Identifiable {
        case speciesSelection
        case visionKitSubjectLiftPOC

        var id: String { rawValue }
    }

    private enum InputField: Hashable {
        case length
        case weight
        case location
        case story
    }

    init(
        photo: PhotoDraft?,
        recognition: NativeRecognitionResult? = nil,
        maskOverlayData: Data? = nil,
        visionPOCSummary: String? = nil,
        isRunningVisionPOC: Bool = false,
        hasRunVisionPOC: Bool = false,
        onRunVisionMaskDiagnostics: (@MainActor () async -> Void)? = nil
    ) {
        self.photo = photo
        self.recognition = recognition
        self.maskOverlayData = maskOverlayData
        self.visionPOCSummary = visionPOCSummary
        self.isRunningVisionPOC = isRunningVisionPOC
        self.hasRunVisionPOC = hasRunVisionPOC
        self.onRunVisionMaskDiagnostics = onRunVisionMaskDiagnostics
        _selectedSpeciesKey = State(initialValue: recognition?.predictions.first?.speciesKey ?? "")
        _capturedAt = State(initialValue: photo?.capturedAt ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let recognition {
                    Section("识别结果") {
                        VStack(alignment: .leading, spacing: 12) {
                            if let photo {
                                PhotoPreview(data: maskOverlayData ?? photo.data)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 280)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                    .accessibilityIdentifier("recognition-result-photo-preview")
                            }

                            if let prediction = recognition.predictions.first {
                                Text("模型识别：\(prediction.commonNameZh)")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(AppPalette.deepLake)
                                    .accessibilityIdentifier("recognition-predicted-species")
                            }

                            Text(maskOverlayData == nil
                                 ? "识鱼记录流程通过，轮廓待验"
                                 : "Vision Mask 候选轮廓已叠加（待真机与人工验收）")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(maskOverlayData == nil ? AppPalette.mistBlueGray : AppPalette.deepLake)
                                .accessibilityIdentifier("mask-acceptance-status")

                            if let visionPOCSummary {
                                Text("Vision 诊断：\(visionPOCSummary)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AppPalette.mistBlueGray)
                                    .accessibilityIdentifier("vision-foreground-instance-poc-summary")
                            }

                            if let onRunVisionMaskDiagnostics {
                                Button {
                                    Task { await onRunVisionMaskDiagnostics() }
                                } label: {
                                    if isRunningVisionPOC {
                                        ProgressView("正在运行 Foreground Instance POC…")
                                    } else if hasRunVisionPOC {
                                        Label("本次 Foreground POC 已结束", systemImage: "checkmark")
                                    } else {
                                        Label("运行 Foreground Instance POC", systemImage: "viewfinder")
                                    }
                                }
                                .disabled(isRunningVisionPOC || hasRunVisionPOC)
                                .accessibilityIdentifier("run-vision-mask-diagnostics")
                            }

                            if photo != nil, recognition != nil {
                                Button {
                                    activeSheet = .visionKitSubjectLiftPOC
                                } label: {
                                    Label("VisionKit 主体提取 POC", systemImage: "person.crop.rectangle")
                                }
                                .accessibilityIdentifier("run-visionkit-subject-lift-poc")
                            }

                            Text("识别编号 · \(recognition.timingContext.attemptID.uuidString.lowercased())")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppPalette.mistBlueGray)
                                .accessibilityIdentifier("recognition-attempt-id")
                        }
                    }
                }

                if recognition == nil, let photo {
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
                        Button {
                            activeSheet = .speciesSelection
                        } label: {
                            HStack {
                                Text(recognition?.predictions.first == nil ? "选择鱼种" : "确认或修改鱼种")
                                Spacer()
                                Text(species.first(where: { $0.speciesKey == selectedSpeciesKey })?.commonNameZh ?? "")
                                    .foregroundStyle(AppPalette.mistBlueGray)
                                Image(systemName: "chevron.up.chevron.down")
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("catch-species-picker")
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

                Section {
                    Text("记录保存在本机，可在鱼获详情中查看。")
                        .font(.caption)
                        .foregroundStyle(AppPalette.mistBlueGray)
                }
            }
            .navigationTitle(recognition == nil ? "记录鱼获" : "识鱼结果")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .visionKitSubjectLiftPOC:
                    if #available(iOS 17.0, *), let photo, let recognition {
                        VisionKitSubjectLiftPOCView(photo: photo, recognition: recognition)
                    } else {
                        ContentUnavailableView(
                            "VisionKit POC 不可用",
                            systemImage: "exclamationmark.triangle",
                            description: Text("需要支持 VisionKit 主体提取的 iOS 设备。")
                        )
                    }
                case .speciesSelection:
                    NavigationStack {
                        List(species) { item in
                            Button {
                                selectedSpeciesKey = item.speciesKey
                                activeSheet = nil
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
                        .navigationTitle("确认或修改鱼种")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("取消") { activeSheet = nil }
                            }
                        }
                    }
                    .presentationDetents([.medium, .large])
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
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
            ?? UUID().uuidString.lowercased()
        let modelVersion = recognition.map(recognitionModelVersion) ?? "MANUAL_ENTRY"
        var photoFileName: String?
        var recordWasPersisted = false
        let timingContext = recognition?.timingContext ?? photo.map {
            RecognitionTimingContext(
                sessionID: $0.id,
                attemptID: UUID(),
                imageID: $0.id.uuidString,
                photoSHA256: $0.imageSHA256
            )
        }
        let saveStartedAt = RecognitionTimepoint.now

        do {
            let existingRecords = try modelContext.fetch(FetchDescriptor<SavedFishCatch>())
            guard !existingRecords.contains(where: { $0.clientRecordID == clientRecordID }) else {
                saveConfirmation = "这次识别尝试已经保存，鱼获记录不会重复创建。"
                return
            }

            if let photo {
                photoFileName = try CatchPhotoStorage.save(photo.data, clientRecordID: clientRecordID)
            }

            let prediction = recognition?.predictions.first
            let record = SavedFishCatch(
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
            saveError = "保存失败。请检查设备存储空间后重试。\n\(error.localizedDescription)"
            if !recordWasPersisted {
                CatchPhotoStorage.remove(fileName: photoFileName)
            }
            return
        }

        let readbackStartedAt = RecognitionTimepoint.now
        do {
            let savedRecords = try modelContext.fetch(FetchDescriptor<SavedFishCatch>())
            guard let savedRecord = savedRecords.first(where: { $0.clientRecordID == clientRecordID }),
                  savedRecord.speciesKey == selectedSpecies.speciesKey,
                  savedRecord.speciesID == nil,
                  savedRecord.speciesName == selectedSpecies.commonNameZh,
                  savedRecord.predictedSpeciesKey == recognition?.predictions.first?.speciesKey,
                  savedRecord.predictedSpeciesName == recognition?.predictions.first?.commonNameZh,
                  savedRecord.predictedClassIndex == recognition?.predictions.first?.classIndex,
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
                        modelVersion: modelVersion,
                        stage: .catchReadback,
                        startedAt: readbackStartedAt,
                        endedAt: RecognitionTimepoint.now,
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
                    do {
                        try await RecognitionEvidenceExporter.persistConfirmedRecognitionEvidence(
                            context: recognition.timingContext,
                            result: recognition
                        )
                    } catch {
                        saveError = "鱼获已保存并完成回读，但本次识别 Evidence ZIP 未能生成。请检查设备存储空间后重试。"
                        return
                    }
                }
            }
            saveConfirmation = "已保存到本机，并完成鱼种、时间和照片标识回读。"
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
