import CryptoKit
import Foundation
import ImageIO

struct PhotoDraft: Identifiable, Sendable {
    let id: UUID
    let data: Data
    let imageSHA256: String
    let capturedAt: Date
    let pixelWidth: Int?
    let pixelHeight: Int?
    let exifOrientation: Int?

    init(data: Data, receivedAt: Date = .now) {
        id = UUID()
        self.data = data
        imageSHA256 = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()

        let metadata = Self.readMetadata(from: data)
        capturedAt = metadata.captureDate ?? receivedAt
        pixelWidth = metadata.width
        pixelHeight = metadata.height
        exifOrientation = metadata.orientation
    }

    private static func readMetadata(from data: Data) -> (width: Int?, height: Int?, orientation: Int?, captureDate: Date?) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return (nil, nil, nil, nil)
        }

        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let dateText = exif?[kCGImagePropertyExifDateTimeOriginal] as? String
        let captureDate = dateText.flatMap {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            return formatter.date(from: $0)
        }

        return (width, height, orientation, captureDate)
    }
}
