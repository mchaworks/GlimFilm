import AVFoundation
import UIKit

final class CameraManager: NSObject, ObservableObject,
                           AVCaptureVideoDataOutputSampleBufferDelegate,
                           AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "cam.session")
    private let videoQueue = DispatchQueue(label: "cam.video")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var curPos: AVCaptureDevice.Position = .back
    private var configured = false

    @Published var position: AVCaptureDevice.Position = .back

    var onFrame: ((CVPixelBuffer) -> Void)?
    var onPhoto: ((CVPixelBuffer, AVCaptureDevice.Position) -> Void)?

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { return }
            self.sessionQueue.async {
                if !self.configured { self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .photo
        setInput(.back)
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        session.commitConfiguration()
        updateConnection()
        configured = true
    }

    private func setInput(_ pos: AVCaptureDevice.Position) {
        if let i = input { session.removeInput(i) }
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
              let inp = try? AVCaptureDeviceInput(device: dev),
              session.canAddInput(inp)
        else { return }
        session.addInput(inp)
        input = inp
        curPos = pos
    }

    private func updateConnection() {
        guard let c = videoOutput.connection(with: .video) else { return }
        if c.isVideoOrientationSupported { c.videoOrientation = .portrait }
        if c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = (curPos == .front)
        }
    }

    func flip() {
        sessionQueue.async {
            let newPos: AVCaptureDevice.Position = self.curPos == .back ? .front : .back
            self.session.beginConfiguration()
            self.setInput(newPos)
            self.session.commitConfiguration()
            self.updateConnection()
            let p = self.curPos
            DispatchQueue.main.async { self.position = p }
        }
    }

    func setZoom(_ z: CGFloat) {
        sessionQueue.async {
            guard let d = self.input?.device, (try? d.lockForConfiguration()) != nil else { return }
            d.videoZoomFactor = max(1, min(d.activeFormat.videoMaxZoomFactor, z))
            d.unlockForConfiguration()
        }
    }

    func setBias(_ v: Float) {
        sessionQueue.async {
            guard let d = self.input?.device, (try? d.lockForConfiguration()) != nil else { return }
            d.setExposureTargetBias(max(d.minExposureTargetBias, min(d.maxExposureTargetBias, v)), completionHandler: nil)
            d.unlockForConfiguration()
        }
    }

    func capture(flash: Bool) {
        sessionQueue.async {
            let fmt: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            let s = AVCapturePhotoSettings(format: fmt)
            if flash && self.photoOutput.supportedFlashModes.contains(.on) { s.flashMode = .on }
            self.photoOutput.capturePhoto(with: s, delegate: self)
        }
    }

    // MARK: delegates
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(pb)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let pb = photo.pixelBuffer else { return }
        onPhoto?(pb, curPos)
    }
}
