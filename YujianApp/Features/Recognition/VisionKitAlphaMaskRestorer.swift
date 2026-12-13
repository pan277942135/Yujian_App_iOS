import CoreGraphics
import Foundation
import ImageIO

struct VisionKitAlphaMaskRestorationResult: Sendable {
    let status: String
    let alphaMask: Data?
    let transparentPNG: Data?
    let width: Int?
    let height: Int?
    let nonTransparentPixelCount: Int?
    let nonTransparentBounds: VisionKitAlphaBounds?
    let coordinateMapping: String
    let failureCode: String?
}

/// Restores a VisionKit subject PNG only when its relationship to the original
/// image is explicitly known. Dimensions or Subject.bounds alone do not prove
/// where a cropped image belongs, so the unverified case returns no Mask.
enum VisionKitAlphaMaskRestorer {
    static func restore(
        subjectAlpha: Data,
        subjectWidth: Int,
        subjectHeight: Int,
        sourceWidth: Int,
        sourceHeight: Int,
        subjectBoundsNormalizedTopLeft: CGRect,
        fullCanvasAlignmentVerified: Bool = false,
        verifiedCropRectInSourcePixels: CGRect? = nil
    ) -> VisionKitAlphaMaskRestorationResult {
        guard subjectWidth > 0, subjectHeight > 0,
              sourceWidth > 0, sourceHeight > 0,
              subjectWidth <= Int.max / subjectHeight,
              subjectAlpha.count == subjectWidth * subjectHeight,
              !subjectBoundsNormalizedTopLeft.isNull,
              !subjectBoundsNormalizedTopLeft.isEmpty,
              subjectBoundsNormalizedTopLeft.minX >= 0,
              subjectBoundsNormalizedTopLeft.minY >= 0,
              subjectBoundsNormalizedTopLeft.maxX <= 1,
              subjectBoundsNormalizedTopLeft.maxY <= 1
        else {
            return failed("INVALID_ALPHA_OR_GEOMETRY")
        }

        let restoredAlpha: Data
        let mapping: String
        if fullCanvasAlignmentVerified,
           subjectWidth == sourceWidth,
           subjectHeight == sourceHeight {
            restoredAlpha = subjectAlpha
            mapping = "VERIFIED_FULL_CANVAS_PIXEL_ALIGNMENT"
        } else if let crop = verifiedCropRectInSourcePixels,
                  let placed = placeCrop(
                    subjectAlpha,
                    width: subjectWidth,
                    height: subjectHeight,
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    cropRect: crop
                  ) {
            restoredAlpha = placed
            mapping = "VERIFIED_CROP_RECT_UNIFORM_SCALE"
        } else {
            return VisionKitAlphaMaskRestorationResult(
                status: "COORDINATE_MAPPING_UNVERIFIED",
                alphaMask: nil,
                transparentPNG: nil,
                width: sourceWidth,
                height: sourceHeight,
                nonTransparentPixelCount: nil,
                nonTransparentBounds: nil,
                coordinateMapping: "NOT_RESTORED",
                failureCode: "IMAGE_FOR_CROP_RELATIONSHIP_NOT_VERIFIED"
            )
        }

        let alphaStats: VisionKitAlphaStatistics
        let png: Data
        do {
            alphaStats = try VisionKitAlphaAnalyzer.analyzeAlphaBytes(
                restoredAlpha,
                width: sourceWidth,
                height: sourceHeight
            )
            png = try transparentPNG(from: restoredAlpha, width: sourceWidth, height: sourceHeight)
        } catch {
            return failed("ALPHA_MASK_ENCODING_FAILED")
        }
        guard alphaStats.nonTransparentPixelCount > 0,
              let bounds = alphaStats.nonTransparentBounds
        else { return failed("EMPTY_RESTORED_MASK") }
        return VisionKitAlphaMaskRestorationResult(
            status: "RESTORED_DIAGNOSTIC_ONLY",
            alphaMask: restoredAlpha,
            transparentPNG: png,
            width: sourceWidth,
            height: sourceHeight,
            nonTransparentPixelCount: alphaStats.nonTransparentPixelCount,
            nonTransparentBounds: bounds,
            coordinateMapping: mapping,
            failureCode: nil
        )
    }

    private static func placeCrop(
        _ alpha: Data,
        width: Int,
        height: Int,
        sourceWidth: Int,
        sourceHeight: Int,
        cropRect: CGRect
    ) -> Data? {
        let sourceBounds = CGRect(x: 0, y: 0, width: sourceWidth, height: sourceHeight)
        guard cropRect.width > 0, cropRect.height > 0,
              sourceBounds.contains(cropRect),
              width <= Int.max / height,
              sourceWidth <= Int.max / sourceHeight
        else { return nil }
        let cropAspect = cropRect.width / cropRect.height
        let alphaAspect = CGFloat(width) / CGFloat(height)
        guard abs(cropAspect - alphaAspect) <= max(0.01, alphaAspect * 0.01) else { return nil }

        guard let provider = CGDataProvider(data: alpha as CFData),
              let graySpace = CGColorSpace(name: CGColorSpace.linearGray),
              let source = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: width,
                space: graySpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              )
        else { return nil }
        var gray = [UInt8](repeating: 0, count: sourceWidth * sourceHeight)
        let didRender = gray.withUnsafeMutableBytes { destinationBuffer -> Bool in
            guard let destinationAddress = destinationBuffer.baseAddress,
                  let context = CGContext(
                    data: destinationAddress,
                    width: sourceWidth,
                    height: sourceHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: sourceWidth,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  )
            else { return false }
            context.translateBy(x: 0, y: CGFloat(sourceHeight))
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .high
            context.draw(source, in: cropRect)
            return true
        }
        return didRender ? Data(gray) : nil
    }

    private static func transparentPNG(from alpha: Data, width: Int, height: Int) throws -> Data {
        guard width > 0, height > 0,
              width <= Int.max / 4 / height,
              alpha.count == width * height
        else { throw VisionKitAlphaRestorerError.invalidDimensions }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for index in alpha.indices {
            let value = alpha[index]
            let offset = index * 4
            rgba[offset] = value
            rgba[offset + 1] = value
            rgba[offset + 2] = value
            rgba[offset + 3] = value
        }
        let data = Data(rgba)
        guard let provider = CGDataProvider(data: data as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              )
        else { throw VisionKitAlphaRestorerError.invalidImage }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else {
            throw VisionKitAlphaRestorerError.invalidImage
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw VisionKitAlphaRestorerError.invalidImage }
        return output as Data
    }

    private static func failed(_ code: String) -> VisionKitAlphaMaskRestorationResult {
        VisionKitAlphaMaskRestorationResult(
            status: "RESTORE_FAILED",
            alphaMask: nil,
            transparentPNG: nil,
            width: nil,
            height: nil,
            nonTransparentPixelCount: nil,
            nonTransparentBounds: nil,
            coordinateMapping: "NOT_RESTORED",
            failureCode: code
        )
    }
}

private enum VisionKitAlphaRestorerError: Error {
    case invalidDimensions
    case invalidImage
}
