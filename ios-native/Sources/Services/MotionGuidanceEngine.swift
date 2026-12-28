import CoreMotion
import Foundation
import Observation
import UIKit

/// 60Hz CoreMotion Spatial Guidance Engine driving the Dual-Ring alignment overlay.
@MainActor
@Observable
final class MotionGuidanceEngine {
    var remainingX: Double = 0
    var remainingY: Double = 0
    var progress: Double = 0
    var isAligned: Bool = false

    private let motionManager = CMMotionManager()
    private var baselineAttitude: CMAttitude?
    private var targetX: Double = 0
    private var targetY: Double = 0
    private var alignedSince: Date?
    private var hasLocked = false
    private var onLockCallback: (() -> Void)?

    private let impactHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    func startGuiding(targetOffsetX: Double, targetOffsetY: Double, onLocked: @escaping () -> Void) {
        stop()
        targetX = targetOffsetX
        targetY = targetOffsetY
        remainingX = targetOffsetX
        remainingY = targetOffsetY
        progress = 0
        isAligned = false
        alignedSince = nil
        hasLocked = false
        baselineAttitude = nil
        onLockCallback = onLocked
        impactHaptic.prepare()
        notifyHaptic.prepare()

        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            MainActor.assumeIsolated {
                self.handleMotion(motion)
            }
        }
    }

    func stop() {
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        baselineAttitude = nil
        alignedSince = nil
    }

    func quickAlignForSimulator() {
        guard !hasLocked else { return }
        remainingX = 0
        remainingY = 0
        progress = 1
        isAligned = true
        hasLocked = true
        notifyHaptic.notificationOccurred(.success)
        onLockCallback?()
    }

    private func handleMotion(_ motion: CMDeviceMotion) {
        let attitude = motion.attitude.copy() as! CMAttitude
        if baselineAttitude == nil {
            baselineAttitude = motion.attitude.copy() as? CMAttitude
            return
        }
        guard let base = baselineAttitude else { return }
        attitude.multiply(byInverseOf: base)

        // Convert radians (~16 degrees full alignment sweep) into normalized viewfinder space
        let movedX = max(-0.55, min(0.55, -attitude.yaw / 0.34))
        let movedY = max(-0.55, min(0.55, -attitude.pitch / 0.30))

        var remX = max(-0.45, min(0.45, targetX - movedX))
        var remY = max(-0.42, min(0.42, targetY - movedY))
        let dist = hypot(remX, remY)

        let snapThreshold = 0.065
        let nowAligned = dist <= snapThreshold
        if nowAligned {
            remX *= 0.2
            remY *= 0.2
            if !isAligned {
                impactHaptic.impactOccurred()
            }
        }

        let initDist = max(0.14, hypot(targetX, targetY))
        remainingX = remX
        remainingY = remY
        isAligned = nowAligned
        progress = nowAligned ? 1.0 : max(0, min(1, 1.0 - dist / (initDist * 1.15)))

        if nowAligned && !hasLocked {
            if let since = alignedSince {
                if Date().timeIntervalSince(since) >= 0.36 {
                    hasLocked = true
                    notifyHaptic.notificationOccurred(.success)
                    stop()
                    onLockCallback?()
                }
            } else {
                alignedSince = Date()
            }
        } else if !nowAligned {
            alignedSince = nil
        }
    }
}
