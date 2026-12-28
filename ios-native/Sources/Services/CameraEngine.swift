import AVFoundation
import CoreImage
import Photos
import UIKit

/// Native multi-lens iOS Camera Engine supporting:
/// - Virtual multi-camera seamless zoom (0.5x / 1x / 1.5x / 2x / 4x)
/// - Smooth optical zoom ramping
/// - Real-time LiDAR / dual-cam Depth output when hardware supports it
/// - High-res photo capture + direct Apple Photos library saving
final class CameraEngine: NSObject {
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.lumina.camera.session")
    private let videoOutputQueue = DispatchQueue(label: "com.lumina.camera.video")
    private let depthOutputQueue = DispatchQueue(label: "com.lumina.camera.depth")

    private var videoDeviceInput: AVCaptureDeviceInput?
    private let photoOutput = AVCapturePhotoOutput()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let depthDataOutput = AVCaptureDepthDataOutput()
    private let ciContext = CIContext()

    private var currentPosition: AVCaptureDevice.Position = .back
    private var baseOneXFactor: CGFloat = 1.0
    private var latestPixelBuffer: CVPixelBuffer?
    private let bufferLock = NSLock()

    private var latestDepthMeters: Double?
    private let depthLock = NSLock()

    private var photoContinuation: CheckedContinuation<UIImage, Error>?

    var onVideoFrame: ((CVPixelBuffer, Double?) -> Void)?
    var onPermissionStatus: ((AVAuthorizationStatus) -> Void)?

    func configureAndStart() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        onPermissionStatus?(status)

        switch status {
        case .authorized:
            sessionQueue.async { [weak self] in self?.setupSession() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                self?.onPermissionStatus?(granted ? .authorized : .denied)
                if granted {
                    self?.sessionQueue.async { self?.setupSession() }
                }
            }
        default:
            break
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.currentPosition = (self.currentPosition == .back) ? .front : .back
            self.setupSession()
        }
    }

    /// Maps logical display zoom (0.5, 1.0, 1.5, 2.0, 4.0) onto the hardware virtual camera factor
    /// and applies a smooth optical ramp.
    func setSmoothZoom(_ logicalZoom: Double, animated: Bool = true) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDeviceInput?.device else { return }
            let targetFactor = max(
                device.minAvailableVideoZoomFactor,
                min(device.maxAvailableVideoZoomFactor, CGFloat(logicalZoom) * self.baseOneXFactor)
            )
            do {
                try device.lockForConfiguration()
                if animated {
                    device.ramp(toVideoZoomFactor: targetFactor, withRate: 5.5)
                } else {
                    device.videoZoomFactor = targetFactor
                }
                device.unlockForConfiguration()
            } catch {
                // Ignore transient configuration lock failures
            }
        }
    }

    func focus(at normalizedPoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.videoDeviceInput?.device else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = normalizedPoint
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = normalizedPoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func snapshotCurrentFrame() -> UIImage? {
        bufferLock.lock()
        let buffer = latestPixelBuffer
        bufferLock.unlock()
        guard let buffer else { return nil }

        let ciImage = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
    }

    func captureHighResPhoto() async throws -> UIImage {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: NSError(domain: "CameraEngine", code: -1))
                    return
                }
                self.photoContinuation = continuation
                let settings = AVCapturePhotoSettings()
                settings.photoQualityPrioritization = .balanced
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func saveToApplePhotos(_ imageData: Data) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        return await withCheckedContinuation { cont in
            PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: imageData, options: nil)
            } completionHandler: { success, _ in
                cont.resume(returning: success)
            }
        }
    }

    // MARK: - Private Session Setup

    private func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }

        guard let device = bestCameraDevice(for: currentPosition),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        videoDeviceInput = input

        // On multi-camera devices with ultra-wide, 1.0x main lens starts at the first switch-over factor (typically 2.0)
        if currentPosition == .back,
           let firstSwitch = device.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue,
           device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera {
            baseOneXFactor = CGFloat(firstSwitch)
        } else {
            baseOneXFactor = 1.0
        }

        try? device.lockForConfiguration()
        device.videoZoomFactor = min(max(baseOneXFactor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
        device.unlockForConfiguration()

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .quality
        }

        videoDataOutput.alwaysDiscardsLateVideoFrames = true
        videoDataOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ]
        videoDataOutput.setSampleBufferDelegate(self, queue: videoOutputQueue)
        if session.canAddOutput(videoDataOutput) {
            session.addOutput(videoDataOutput)
            if let conn = videoDataOutput.connection(with: .video), conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
        }

        // Optional LiDAR / Stereo Depth output for precision subject distance estimation
        if !device.activeFormat.supportedDepthDataFormats.isEmpty,
           session.canAddOutput(depthDataOutput) {
            depthDataOutput.isFilteringEnabled = true
            depthDataOutput.setDelegate(self, callbackQueue: depthOutputQueue)
            session.addOutput(depthDataOutput)
            if let conn = depthDataOutput.connection(with: .depthData) {
                conn.isEnabled = true
            }
        }

        session.commitConfiguration()

        if !session.isRunning {
            session.startRunning()
        }
    }

    private func bestCameraDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = position == .back
            ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            : [.builtInTrueDepthCamera, .builtInWideAngleCamera]
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: position
        )
        return discovery.devices.first
    }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        bufferLock.lock()
        latestPixelBuffer = buffer
        bufferLock.unlock()

        depthLock.lock()
        let depthM = latestDepthMeters
        depthLock.unlock()

        onVideoFrame?(buffer, depthM)
    }
}

extension CameraEngine: AVCaptureDepthDataOutputDelegate {
    func depthDataOutput(
        _ output: AVCaptureDepthDataOutput,
        didOutput depthData: AVDepthData,
        timestamp: CMTime,
        connection: AVCaptureConnection
    ) {
        let converted = depthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
        let map = converted.depthDataMap
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }

        let w = CVPixelBufferGetWidth(map)
        let h = CVPixelBufferGetHeight(map)
        guard let base = CVPixelBufferGetBaseAddress(map)?.assumingMemoryBound(to: Float32.self),
              w > 4, h > 4 else { return }

        // Sample median-like center patch where primary subject typically sits
        let cx = w / 2
        let cy = h / 2
        var samples: [Double] = []
        for dy in -2...2 {
            for dx in -2...2 {
                let val = Double(base[(cy + dy) * w + (cx + dx)])
                if val.isFinite && val > 0.25 && val < 8.0 {
                    samples.append(val)
                }
            }
        }
        guard !samples.isEmpty else { return }
        samples.sort()
        let median = samples[samples.count / 2]

        depthLock.lock()
        latestDepthMeters = median
        depthLock.unlock()
    }
}

extension CameraEngine: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error {
            photoContinuation?.resume(throwing: error)
            photoContinuation = nil
            return
        }
        guard let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            photoContinuation?.resume(throwing: NSError(domain: "CameraEngine", code: -2))
            photoContinuation = nil
            return
        }
        photoContinuation?.resume(returning: image)
        photoContinuation = nil
    }
}
