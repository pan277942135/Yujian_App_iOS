import CoreGraphics
import Foundation
import ImageIO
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

    static func decode(_ encoded: Data) throws -> Self {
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

        // Keep full resolution for ordinary camera photos. ImageIO downsamples 48 MP
        // captures before decoding so the experimental path stays within phone memory.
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
        return Self(width: image.width, height: image.height, pixels: rgb)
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
        return Self(width: outputWidth, height: outputHeight, pixels: output)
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
        return Self(width: crop.width, height: crop.height, pixels: result)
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
        return Self(width: outputWidth, height: outputHeight, pixels: output)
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

    /// Produces the classifier's center-fit 224 RGB NCHW tensor. The iOS resampler
    /// follows Core Graphics' filtered draw behavior; pixel parity remains an open gate.
    func classifierTensor(cropBox: NormalizedFishBox, inputSize: Int = 224) throws -> Data {
        let source = try crop(to: cropBox)
        let scale = min(Float(inputSize) / Float(source.width), Float(inputSize) / Float(source.height))
        let drawWidth = Float(source.width) * scale
        let drawHeight = Float(source.height) * scale
        let left = (Float(inputSize) - drawWidth) / 2
        let top = (Float(inputSize) - drawHeight) / 2
        let right = left + drawWidth
        let bottom = top + drawHeight

        let means: [Float] = [0.485, 0.456, 0.406]
        let standardDeviations: [Float] = [0.229, 0.224, 0.225]
        let padding: [Float] = [124, 116, 104]
        let planeSize = inputSize * inputSize
        var values = [Float](repeating: 0, count: planeSize * 3)

        for y in 0..<inputSize {
            let coverageY = max(0, min(Float(y + 1), bottom) - max(Float(y), top))
            for x in 0..<inputSize {
                let coverageX = max(0, min(Float(x + 1), right) - max(Float(x), left))
                let coverage = coverageX * coverageY
                let sourceX = ((Float(x) + 0.5 - left) / scale) - 0.5
                let sourceY = ((Float(y) + 0.5 - top) / scale) - 0.5
                let targetPixel = y * inputSize + x
                for channel in 0..<3 {
                    let sampled = coverage > 0
                        ? sampleBilinear(source, x: sourceX, y: sourceY, channel: channel)
                        : padding[channel]
                    let canvasByte = ((sampled * coverage) + (padding[channel] * (1 - coverage)))
                        .rounded(.toNearestOrAwayFromZero)
                        .clamped(to: 0...255)
                    values[channel * planeSize + targetPixel] =
                        (canvasByte / 255 - means[channel]) / standardDeviations[channel]
                }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }

    private func sampleBilinear(_ image: Self, x: Float, y: Float, channel: Int) -> Float {
        let clampedX = x.clamped(to: 0...Float(image.width - 1))
        let clampedY = y.clamped(to: 0...Float(image.height - 1))
        let x0 = Int(floor(clampedX))
        let y0 = Int(floor(clampedY))
        let x1 = min(x0 + 1, image.width - 1)
        let y1 = min(y0 + 1, image.height - 1)
        let fx = clampedX - Float(x0)
        let fy = clampedY - Float(y0)
        let p00 = Float(image.pixels[(y0 * image.width + x0) * 3 + channel])
        let p10 = Float(image.pixels[(y0 * image.width + x1) * 3 + channel])
        let p01 = Float(image.pixels[(y1 * image.width + x0) * 3 + channel])
        let p11 = Float(image.pixels[(y1 * image.width + x1) * 3 + channel])
        let top = p00 + (p10 - p00) * fx
        let bottom = p01 + (p11 - p01) * fx
        return top + (bottom - top) * fy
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
