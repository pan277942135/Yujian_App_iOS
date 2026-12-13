import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import YujianDomain

enum ModelImagePreprocessorError: Error {
    case invalidImage
    case imageTooLarge
    case unableToRenderPixels
    case invalidCrop
}

/// An upright, row-major RGB8 image shared by the detector and classifier adapters.
struct CanonicalRGBImage: Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt8]
    let decoderIdentity: String

    init(width: Int, height: Int, pixels: [UInt8], decoderIdentity: String = "RGB8 buffer") {
        self.width = width
        self.height = height
        self.pixels = pixels
        self.decoderIdentity = decoderIdentity
    }

    static func decode(_ encoded: Data) throws -> Self {
        guard encoded.count <= 64_000_000 else { throw ModelImagePreprocessorError.imageTooLarge }
        guard let source = CGImageSourceCreateWithData(encoded as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let sourceWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let sourceHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              sourceWidth > 0, sourceHeight > 0
        else {
            throw ModelImagePreprocessorError.invalidImage
        }

        let sourcePixels = sourceWidth.multipliedReportingOverflow(by: sourceHeight)
        guard !sourcePixels.overflow else { throw ModelImagePreprocessorError.imageTooLarge }

        if CGImageSourceGetType(source) as String? == UTType.jpeg.identifier {
            let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
            if let decoded = try decodeUnprofiledJPEG(encoded) {
                return decoded.applyingExifOrientation(orientation)
            }
        }

        // The managed fallback retains ImageIO's color handling for embedded ICC
        // profiles and non-JPEG formats. JPEGs without an ICC profile use the
        // pinned libjpeg-turbo decoder above to match Android's canonical RGB8.
        let maximumDimension = sourcePixels.partialValue > 16_000_000
            ? min(max(sourceWidth, sourceHeight), 4_096)
            : max(sourceWidth, sourceHeight)
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumDimension,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
              image.width > 0, image.height > 0
        else {
            throw ModelImagePreprocessorError.invalidImage
        }

        let pixelCount = image.width.multipliedReportingOverflow(by: image.height)
        guard !pixelCount.overflow, pixelCount.partialValue <= 24_000_000 else {
            throw ModelImagePreprocessorError.imageTooLarge
        }

        var rgba = [UInt8](repeating: 0, count: pixelCount.partialValue * 4)
        let rendered = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let address = buffer.baseAddress,
                  let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: address,
                    width: image.width,
                    height: image.height,
                    bitsPerComponent: 8,
                    bytesPerRow: image.width * 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                        | CGBitmapInfo.byteOrder32Big.rawValue
                  )
            else {
                return false
            }
            context.translateBy(x: 0, y: CGFloat(image.height))
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard rendered else { throw ModelImagePreprocessorError.unableToRenderPixels }

        var rgb = [UInt8](repeating: 0, count: pixelCount.partialValue * 3)
        // CGContext bitmap storage is bottom-up; expose top-to-bottom RGB rows.
        for y in 0..<image.height {
            let targetRow = y * image.width * 3
            let sourceRow = (image.height - 1 - y) * image.width * 4
            for x in 0..<image.width {
                let source = sourceRow + x * 4
                let target = targetRow + x * 3
                rgb[target] = rgba[source]
                rgb[target + 1] = rgba[source + 1]
                rgb[target + 2] = rgba[source + 2]
            }
        }
        let decoder = CGImageSourceGetType(source) as String? == UTType.jpeg.identifier
            ? "ImageIO/CoreGraphics (embedded ICC profile)"
            : "ImageIO/CoreGraphics"
        return Self(width: image.width, height: image.height, pixels: rgb, decoderIdentity: decoder)
    }

    private static func decodeUnprofiledJPEG(_ encoded: Data) throws -> Self? {
        var output: UnsafeMutablePointer<UInt8>?
        var outputWidth = 0
        var outputHeight = 0
        let status = encoded.withUnsafeBytes { bytes -> Int32 in
            guard let address = bytes.bindMemory(to: UInt8.self).baseAddress else { return 1 }
            return YujianJPEGDecodeRGB(
                address,
                bytes.count,
                2_048,
                24_000_000,
                &output,
                &outputWidth,
                &outputHeight
            )
        }
        if status == 2 { return nil }
        guard status == 0, let output, outputWidth > 0, outputHeight > 0 else {
            if status == 3 { throw ModelImagePreprocessorError.imageTooLarge }
            throw ModelImagePreprocessorError.invalidImage
        }
        defer { YujianJPEGFree(output) }
        let byteCount = outputWidth * outputHeight * 3
        let pixels = Array(UnsafeBufferPointer(start: output, count: byteCount))
        return Self(
            width: outputWidth,
            height: outputHeight,
            pixels: pixels,
            decoderIdentity: "libjpeg-turbo 3.2.1 RGB8"
        )
    }

    func applyingExifOrientation(_ orientation: Int) -> Self {
        guard (1...8).contains(orientation), orientation != 1 else { return self }
        let swapsAxes = orientation >= 5
        let outputWidth = swapsAxes ? height : width
        let outputHeight = swapsAxes ? width : height
        var output = [UInt8](repeating: 0, count: outputWidth * outputHeight * 3)
        for y in 0..<height {
            for x in 0..<width {
                let destination: (x: Int, y: Int)
                switch orientation {
                case 2: destination = (width - 1 - x, y)
                case 3: destination = (width - 1 - x, height - 1 - y)
                case 4: destination = (x, height - 1 - y)
                case 5: destination = (y, x)
                case 6: destination = (height - 1 - y, x)
                case 7: destination = (height - 1 - y, width - 1 - x)
                case 8: destination = (y, width - 1 - x)
                default: destination = (x, y)
                }
                let sourceOffset = (y * width + x) * 3
                let destinationOffset = (destination.y * outputWidth + destination.x) * 3
                output[destinationOffset] = pixels[sourceOffset]
                output[destinationOffset + 1] = pixels[sourceOffset + 1]
                output[destinationOffset + 2] = pixels[sourceOffset + 2]
            }
        }
        return Self(
            width: outputWidth,
            height: outputHeight,
            pixels: output,
            decoderIdentity: decoderIdentity
        )
    }

    func rotated(_ attempt: DetectorOrientationAttempt) -> Self {
        guard attempt != .original else { return self }
        let outputWidth = height
        let outputHeight = width
        var output = [UInt8](repeating: 0, count: outputWidth * outputHeight * 3)
        for y in 0..<height {
            for x in 0..<width {
                let destination: (x: Int, y: Int)
                switch attempt {
                case .original:
                    destination = (x, y)
                case .clockwise90:
                    destination = (height - 1 - y, x)
                case .counterclockwise90:
                    destination = (y, width - 1 - x)
                }
                let sourceOffset = (y * width + x) * 3
                let destinationOffset = (destination.y * outputWidth + destination.x) * 3
                output[destinationOffset] = pixels[sourceOffset]
                output[destinationOffset + 1] = pixels[sourceOffset + 1]
                output[destinationOffset + 2] = pixels[sourceOffset + 2]
            }
        }
        return Self(width: outputWidth, height: outputHeight, pixels: output, decoderIdentity: decoderIdentity)
    }

    func crop(to normalizedBox: NormalizedFishBox) throws -> Self {
        guard let crop = normalizedBox.pixelCrop(width: width, height: height),
              crop.width > 0, crop.height > 0
        else {
            throw ModelImagePreprocessorError.invalidCrop
        }
        var result = [UInt8](repeating: 0, count: crop.width * crop.height * 3)
        for y in 0..<crop.height {
            let sourceOffset = ((crop.top + y) * width + crop.left) * 3
            let destinationOffset = y * crop.width * 3
            result[destinationOffset..<(destinationOffset + crop.width * 3)] =
                pixels[sourceOffset..<(sourceOffset + crop.width * 3)]
        }
        return Self(width: crop.width, height: crop.height, pixels: result, decoderIdentity: decoderIdentity)
    }

    /// Reproduces Android's Pillow-compatible separable RGB8 bilinear resize.
    func pillowBilinearResized(width outputWidth: Int, height outputHeight: Int) -> Self {
        guard width != outputWidth || height != outputHeight else { return self }
        let horizontal = coefficients(inputSize: width, outputSize: outputWidth)
        var intermediate = [UInt8](repeating: 0, count: outputWidth * height * 3)

        for y in 0..<height {
            for xOut in 0..<outputWidth {
                let start = horizontal.starts[xOut]
                let weights = horizontal.weights[xOut]
                for channel in 0..<3 {
                    var accumulator = pillowRounding
                    for offset in weights.indices {
                        let sourceOffset = (y * width + start + offset) * 3 + channel
                        accumulator += Int(pixels[sourceOffset]) * weights[offset]
                    }
                    intermediate[(y * outputWidth + xOut) * 3 + channel] = pillowClip(accumulator)
                }
            }
        }

        let vertical = coefficients(inputSize: height, outputSize: outputHeight)
        var output = [UInt8](repeating: 0, count: outputWidth * outputHeight * 3)
        for yOut in 0..<outputHeight {
            let start = vertical.starts[yOut]
            let weights = vertical.weights[yOut]
            for x in 0..<outputWidth {
                for channel in 0..<3 {
                    var accumulator = pillowRounding
                    for offset in weights.indices {
                        let sourceOffset = ((start + offset) * outputWidth + x) * 3 + channel
                        accumulator += Int(intermediate[sourceOffset]) * weights[offset]
                    }
                    output[(yOut * outputWidth + x) * 3 + channel] = pillowClip(accumulator)
                }
            }
        }
        return Self(width: outputWidth, height: outputHeight, pixels: output, decoderIdentity: decoderIdentity)
    }

    func detectorTensor(inputSize: Int = 416) -> (data: Data, scale: Float, drawWidth: Int, drawHeight: Int) {
        let scale = min(Float(inputSize) / Float(width), Float(inputSize) / Float(height))
        let drawWidth = max(1, Int(Float(width) * scale))
        let drawHeight = max(1, Int(Float(height) * scale))
        let resized = pillowBilinearResized(width: drawWidth, height: drawHeight)
        let planeSize = inputSize * inputSize
        var values = [Float](repeating: 114, count: planeSize * 3)
        for y in 0..<drawHeight {
            for x in 0..<drawWidth {
                let source = (y * drawWidth + x) * 3
                let target = y * inputSize + x
                values[target] = Float(resized.pixels[source + 2])
                values[planeSize + target] = Float(resized.pixels[source + 1])
                values[planeSize * 2 + target] = Float(resized.pixels[source])
            }
        }
        return (values.withUnsafeBytes { Data($0) }, scale, drawWidth, drawHeight)
    }

    /// Produces the classifier's Pillow-compatible center-fit 224 RGB NCHW tensor.
    func classifierTensor(cropBox: NormalizedFishBox, inputSize: Int = 224) throws -> Data {
        let source = try crop(to: cropBox)
        return classifierTensor(source: source, inputSize: inputSize)
    }

    func classifierTensor(source: Self, inputSize: Int = 224) -> Data {
        let scale = min(Double(inputSize) / Double(source.width), Double(inputSize) / Double(source.height))
        let drawWidth = max(1, Int(Double(source.width) * scale))
        let drawHeight = max(1, Int(Double(source.height) * scale))
        let resized = source.pillowBilinearResized(width: drawWidth, height: drawHeight)
        let left = (inputSize - drawWidth) / 2
        let top = (inputSize - drawHeight) / 2

        let means: [Float] = [0.485, 0.456, 0.406]
        let standardDeviations: [Float] = [0.229, 0.224, 0.225]
        let padding: [Float] = [124, 116, 104]
        let planeSize = inputSize * inputSize
        var values = [Float](repeating: 0, count: planeSize * 3)

        for y in 0..<inputSize {
            for x in 0..<inputSize {
                let targetPixel = y * inputSize + x
                let isImagePixel = x >= left && x < left + drawWidth && y >= top && y < top + drawHeight
                let sourcePixel = isImagePixel
                    ? ((y - top) * drawWidth + (x - left)) * 3
                    : 0
                for channel in 0..<3 {
                    let canvasByte = isImagePixel
                        ? Float(resized.pixels[sourcePixel + channel])
                        : padding[channel]
                    values[channel * planeSize + targetPixel] =
                        (canvasByte / 255.0 - means[channel]) / standardDeviations[channel]
                }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }

    private func coefficients(inputSize: Int, outputSize: Int) -> PillowCoefficients {
        let scale = Double(inputSize) / Double(outputSize)
        let filterScale = max(scale, 1)
        let support = filterScale
        var starts = [Int](repeating: 0, count: outputSize)
        var weights = [[Int]](repeating: [], count: outputSize)

        for outputIndex in 0..<outputSize {
            let center = (Double(outputIndex) + 0.5) * scale
            let minimum = max(0, Int(center - support + 0.5))
            let maximum = min(inputSize, Int(center + support + 0.5))
            let count = max(0, maximum - minimum)
            var raw = [Double](repeating: 0, count: count)
            var total = 0.0
            for offset in 0..<count {
                let distance = abs((Double(offset + minimum) - center + 0.5) / filterScale)
                let weight = distance < 1 ? 1 - distance : 0
                raw[offset] = weight
                total += weight
            }
            starts[outputIndex] = minimum
            if total != 0 {
                weights[outputIndex] = raw.map { value in
                    let normalized = value / total
                    return Int((normalized * Double(pillowScale)).rounded(.toNearestOrAwayFromZero))
                }
            }
        }
        return PillowCoefficients(starts: starts, weights: weights)
    }

    private func pillowClip(_ accumulator: Int) -> UInt8 {
        UInt8((accumulator >> pillowPrecisionBits).clamped(to: 0...255))
    }

    private var pillowPrecisionBits: Int { 22 }
    private var pillowScale: Int { 1 << pillowPrecisionBits }
    private var pillowRounding: Int { 1 << (pillowPrecisionBits - 1) }
}

private struct PillowCoefficients {
    let starts: [Int]
    let weights: [[Int]]
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
