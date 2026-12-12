import Foundation

/// Candidate inference is enabled only by an explicit controlled-launch setting.
/// Release builds remain closed until model parity and product admission are complete.
enum RecognitionAdmission {
    static let launchArgument = "--recognition-candidate-admission"

    static var isEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "YUJIAN_RECOGNITION_CANDIDATE_ADMISSION") as? Bool == true
            || ProcessInfo.processInfo.arguments.contains(launchArgument)
    }
}
