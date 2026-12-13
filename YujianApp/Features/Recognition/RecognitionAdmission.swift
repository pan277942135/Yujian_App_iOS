import Foundation

/// Candidate inference requires an explicit candidate build flag or controlled launch argument.
/// Standard production builds remain closed until model parity and product admission are complete.
enum RecognitionAdmission {
    static let launchArgument = "--recognition-candidate-admission"

    static var isEnabled: Bool {
        infoPlistAdmissionEnabled || ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    private static var infoPlistAdmissionEnabled: Bool {
        let value = Bundle.main.object(forInfoDictionaryKey: "YUJIAN_RECOGNITION_CANDIDATE_ADMISSION")
        if let enabled = value as? Bool { return enabled }
        guard let setting = value as? String else { return false }
        return ["1", "true", "yes"].contains(setting.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}
