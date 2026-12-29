import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Native GPU CoreImage Film Filter Pipeline + 60fps Live Viewfinder Preview Parameters
enum FilmFilterEngine {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    struct LivePreviewParams {
        var saturation: Double
        var contrast: Double
        var brightness: Double
        var tintColor: Color
        var tintOpacity: Double
        var vignetteOpacity: Double
    }

    static func previewParams(for filter: FilmFilterId, intensity: Double) -> LivePreviewParams {
        let t = max(0, min(1, intensity))
        switch filter {
        case .original:
            return LivePreviewParams(saturation: 1, contrast: 1, brightness: 0, tintColor: .clear, tintOpacity: 0, vignetteOpacity: 0)
        case .cleanGray:
            return LivePreviewParams(
                saturation: 1 - 0.30 * t,
                contrast: 1 + 0.08 * t,
                brightness: 0.02 * t,
                tintColor: Color(red: 0.58, green: 0.64, blue: 0.72),
                tintOpacity: 0.10 * t,
                vignetteOpacity: 0.20 * t
            )
        case .classicChrome:
            return LivePreviewParams(
                saturation: 1 - 0.14 * t,
                contrast: 1 + 0.12 * t,
                brightness: 0.0,
                tintColor: Color(red: 0.85, green: 0.55, blue: 0.20),
                tintOpacity: 0.09 * t,
                vignetteOpacity: 0.25 * t
            )
        case .warmFilm:
            return LivePreviewParams(
                saturation: 1 + 0.12 * t,
                contrast: 1 + 0.05 * t,
                brightness: 0.02 * t,
                tintColor: Color(red: 0.96, green: 0.62, blue: 0.05),
                tintOpacity: 0.14 * t,
                vignetteOpacity: 0.22 * t
            )
        case .airySoft:
            return LivePreviewParams(
                saturation: 1 - 0.08 * t,
                contrast: 1 - 0.08 * t,
                brightness: 0.07 * t,
                tintColor: Color(red: 0.86, green: 0.94, blue: 1.0),
                tintOpacity: 0.13 * t,
                vignetteOpacity: 0.06 * t
            )
        case .noirCinema:
            return LivePreviewParams(
                saturation: 1 - 1.0 * t,
                contrast: 1 + 0.26 * t,
                brightness: -0.02 * t,
                tintColor: .clear,
                tintOpacity: 0,
                vignetteOpacity: 0.34 * t
            )
        case .tealAmber:
            return LivePreviewParams(
                saturation: 1 + 0.18 * t,
                contrast: 1 + 0.14 * t,
                brightness: 0.0,
                tintColor: Color(red: 0.02, green: 0.52, blue: 0.78),
                tintOpacity: 0.11 * t,
                vignetteOpacity: 0.28 * t
            )
        }
    }

    static func swatchColors(for filter: FilmFilterId) -> [Color] {
        switch filter {
        case .original: return [Color(white: 0.85), Color(white: 0.45)]
        case .cleanGray: return [Color(red: 0.79, green: 0.84, blue: 0.88), Color(red: 0.28, green: 0.33, blue: 0.41)]
        case .classicChrome: return [Color(red: 0.84, green: 0.72, blue: 0.57), Color(red: 0.29, green: 0.33, blue: 0.39)]
        case .warmFilm: return [Color(red: 0.98, green: 0.75, blue: 0.14), Color(red: 0.60, green: 0.20, blue: 0.07)]
        case .airySoft: return [Color(red: 0.73, green: 0.90, blue: 0.99), Color(red: 0.96, green: 0.82, blue: 1.0)]
        case .noirCinema: return [Color(white: 0.95), Color(white: 0.10)]
        case .tealAmber: return [Color(red: 0.05, green: 0.65, blue: 0.91), Color(red: 0.92, green: 0.35, blue: 0.05)]
        }
    }

    /// GPU-accelerated CoreImage rendering baked into captured high-resolution UIImage
    static func apply(filter: FilmFilterId, intensity: Double, to image: UIImage) -> UIImage {
        let t = Float(max(0, min(1, intensity)))
        guard filter != .original, t > 0.01, let ciInput = CIImage(image: image) else {
            return image
        }

        var output = ciInput

        switch filter {
        case .original:
            return image

        case .cleanGray:
            let cc = CIFilter.colorControls()
            cc.inputImage = output
            cc.saturation = 1.0 - 0.30 * t
            cc.contrast = 1.0 + 0.08 * t
            cc.brightness = 0.015 * t
            if let img = cc.outputImage { output = img }

            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = output
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: CGFloat(6500 + 650 * t), y: 0)
            if let img = temp.outputImage { output = img }

            output = applyVignette(output, intensity: 0.55 * t)

        case .classicChrome:
            let sepia = CIFilter.sepiaTone()
            sepia.inputImage = output
            sepia.intensity = 0.16 * t
            if let img = sepia.outputImage { output = img }

            let cc = CIFilter.colorControls()
            cc.inputImage = output
            cc.saturation = 1.0 - 0.12 * t
            cc.contrast = 1.0 + 0.12 * t
            if let img = cc.outputImage { output = img }

            output = applyVignette(output, intensity: 0.75 * t)

        case .warmFilm:
            let sepia = CIFilter.sepiaTone()
            sepia.inputImage = output
            sepia.intensity = 0.26 * t
            if let img = sepia.outputImage { output = img }

            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = output
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: CGFloat(6500 - 1100 * t), y: 0)
            if let img = temp.outputImage { output = img }

            let cc = CIFilter.colorControls()
            cc.inputImage = output
            cc.saturation = 1.0 + 0.10 * t
            cc.contrast = 1.0 + 0.05 * t
            if let img = cc.outputImage { output = img }

            output = applyVignette(output, intensity: 0.65 * t)

        case .airySoft:
            let cc = CIFilter.colorControls()
            cc.inputImage = output
            cc.saturation = 1.0 - 0.08 * t
            cc.contrast = 1.0 - 0.08 * t
            cc.brightness = 0.06 * t
            if let img = cc.outputImage { output = img }

            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = output
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: CGFloat(6500 + 500 * t), y: 0)
            if let img = temp.outputImage { output = img }

        case .noirCinema:
            let cc = CIFilter.colorControls()
            cc.inputImage = output
            cc.saturation = max(0, 1.0 - 1.0 * t)
            cc.contrast = 1.0 + 0.25 * t
            cc.brightness = -0.02 * t
            if let img = cc.outputImage { output = img }

            output = applyVignette(output, intensity: 1.05 * t)

        case .tealAmber:
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = output
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: CGFloat(6500 + 700 * t), y: CGFloat(-18 * t))
            if let img = temp.outputImage { output = img }

            let cc = CIFilter.colorControls()
            cc.inputImage = output
            cc.saturation = 1.0 + 0.16 * t
            cc.contrast = 1.0 + 0.14 * t
            if let img = cc.outputImage { output = img }

            output = applyVignette(output, intensity: 0.85 * t)
        }

        let extent = ciInput.extent
        guard let cgImg = context.createCGImage(output, from: extent) else {
            return image
        }
        return UIImage(cgImage: cgImg, scale: image.scale, orientation: image.imageOrientation)
    }

    private static func applyVignette(_ input: CIImage, intensity: Float) -> CIImage {
        let vig = CIFilter.vignette()
        vig.inputImage = input
        vig.intensity = intensity
        vig.radius = 1.8
        return vig.outputImage ?? input
    }
}
