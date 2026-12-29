import Foundation

/// Candidate inference is enabled only by an explicit controlled-launch setting.
/// Release builds remain closed until model parity and product admission are complete.
enum RecognitionAdmission {
    static let launchArgument = "--recognition-candidate-admission"

    static func requested(_ argument: String) -> Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains(argument)
        #else
        return false
        #endif
    }

    static var isEnabled: Bool {
        #if DEBUG
        let value = Bundle.main.object(forInfoDictionaryKey: "YUJIAN_RECOGNITION_CANDIDATE_ADMISSION")
        let flag = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (value as? Bool == true) || ["yes", "true", "1"].contains(flag ?? "") || requested(launchArgument)
        #else
        return false
        #endif
    }
}
