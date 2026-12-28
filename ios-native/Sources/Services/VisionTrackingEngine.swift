import CoreVideo
import Foundation
import Vision

/// On-device real-time Apple Vision subject detector & distance estimator (10-15fps throttled).
/// - Portrait (Romy): VNDetectHumanRectanglesRequest + VNDetectFaceRectanglesRequest
/// - Scenery/Food (Nick): VNGenerateAttentionBasedSaliencyImageRequest
/// - Fuses LiDAR / stereo depth when available, otherwise estimates distance via focal-length + subject height.
final class VisionTrackingEngine {
    private var lastProcessedAt: CFAbsoluteTime = 0
    private var smoothBox: NormalizedRect = .defaultCenter
    private var smoothDistance: Double = 2.0
    private var prevCenter: CGPoint?
    private var smoothSteadiness: Double = 0.85
    private var hasInit = false

    func process(
        pixelBuffer: CVPixelBuffer,
        hardwareDepthMeters: Double?,
        photographer: PhotographerId,
        currentZoom: Double
    ) -> SubjectTrackingState? {
        let now = CFAbsoluteTimeGetCurrent()
        // Throttle Vision inference to ~12fps to keep thermals & battery cool
        guard now - lastProcessedAt >= 0.082 else { return nil }
        lastProcessedAt = now

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        var detectedBox: NormalizedRect?
        var confidence: Double = 0

        if photographer == .romy {
            let humanReq = VNDetectHumanRectanglesRequest()
            humanReq.upperBodyOnly = false
            let faceReq = VNDetectFaceRectanglesRequest()
            try? handler.perform([humanReq, faceReq])

            if let bestHuman = humanReq.results?.max(by: { ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height) }) {
                detectedBox = Self.visionRectToTopLeft(bestHuman.boundingBox)
                confidence = Double(bestHuman.confidence)
            } else if let bestFace = faceReq.results?.first {
                // Expand face box heuristically into an upper-body subject box
                let f = Self.visionRectToTopLeft(bestFace.boundingBox)
                detectedBox = NormalizedRect(
                    x: f.x - f.w * 0.9,
                    y: f.y - f.h * 0.25,
                    w: f.w * 2.8,
                    h: f.h * 3.8
                ).clamped()
                confidence = Double(bestFace.confidence)
            }
        } else {
            let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()
            try? handler.perform([saliencyReq])
            if let salient = saliencyReq.results?.first?.salientObjects?.first {
                detectedBox = Self.visionRectToTopLeft(salient.boundingBox)
                confidence = Double(salient.confidence)
            }
        }

        let rawBox = detectedBox ?? .defaultCenter
        let alpha = hasInit ? 0.22 : 1.0
        smoothBox = NormalizedRect(
            x: smoothBox.x + (rawBox.x - smoothBox.x) * alpha,
            y: smoothBox.y + (rawBox.y - smoothBox.y) * alpha,
            w: smoothBox.w + (rawBox.w - smoothBox.w) * alpha,
            h: smoothBox.h + (rawBox.h - smoothBox.h) * alpha
        )

        // Frame steadiness via subject center displacement
        let center = CGPoint(x: rawBox.x + rawBox.w / 2, y: rawBox.y + rawBox.h / 2)
        if let prev = prevCenter {
            let move = hypot(center.x - prev.x, center.y - prev.y)
            let instantSteady = max(0, min(1, 1 - (move - 0.005) / 0.06))
            smoothSteadiness = smoothSteadiness * 0.72 + instantSteady * 0.28
        }
        prevCenter = center

        // Distance fusion: prefer LiDAR/Depth when present, else pinhole height estimate
        let rawDistance: Double
        let usedHardwareDepth: Bool
        if let depth = hardwareDepthMeters, depth > 0.3 && depth < 6.0 {
            rawDistance = depth
            usedHardwareDepth = true
        } else {
            let refConst = photographer == .romy ? 1.24 : 0.65
            let effectiveH = max(0.2, smoothBox.h / max(0.5, sqrt(currentZoom)))
            rawDistance = min(max(refConst / effectiveH, 0.5), 4.8)
            usedHardwareDepth = false
        }

        smoothDistance = hasInit ? (smoothDistance * 0.78 + rawDistance * 0.22) : rawDistance
        hasInit = true

        let range = photographer.idealDistanceRange
        let status: DistanceStatus
        if detectedBox == nil {
            status = .searching
        } else if smoothDistance < range.lowerBound {
            status = .tooClose
        } else if smoothDistance > range.upperBound {
            status = .tooFar
        } else {
            status = .ideal
        }

        return SubjectTrackingState(
            detected: detectedBox != nil,
            label: photographer.defaultSubjectLabel,
            box: smoothBox,
            estimatedDistanceM: (smoothDistance * 10).rounded() / 10,
            distanceStatus: status,
            steadiness: smoothSteadiness,
            confidence: confidence,
            usedHardwareDepth: usedHardwareDepth
        )
    }

    private static func visionRectToTopLeft(_ rect: CGRect) -> NormalizedRect {
        // Vision uses bottom-left origin; SwiftUI uses top-left origin
        NormalizedRect(
            x: Double(rect.origin.x),
            y: Double(1.0 - rect.origin.y - rect.size.height),
            w: Double(rect.size.width),
            h: Double(rect.size.height)
        ).clamped()
    }
}
