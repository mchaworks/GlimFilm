import SwiftUI
import MetalKit
import AVFoundation
import Photos
import ImageIO

@main
struct GlimFilmApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

final class CamModel: ObservableObject {
    let camera = CameraManager()
    let renderer: Renderer = Renderer()!
    private let work = DispatchQueue(label: "cam.process", qos: .userInitiated)
    @Published var presetIndex = min(max(UserDefaults.standard.integer(forKey: "preset"), 0), Presets.all.count - 1) {
        didSet {
            renderer.params = Presets.all[presetIndex].params
            UserDefaults.standard.set(presetIndex, forKey: "preset")
        }
    }
    @Published var dateStamp = true
    @Published var flash = false { didSet { renderer.flashOn = flash } }
    @Published var zoom: CGFloat = 1   // kotak frame: foto di-crop segini
    @Published var ev = 0 { didSet { camera.setBias(Float(ev)) } }
    @Published var timer = 0
    @Published var multi = false { didSet { if !multi { first = nil } } }
    @Published var first: UIImage?
    @Published var thumb: UIImage?
    @Published var shots = UserDefaults.standard.integer(forKey: "shots") {
        didSet { UserDefaults.standard.set(shots, forKey: "shots") }
    }

    init() {
        renderer.params = Presets.all[presetIndex].params
        let r = renderer
        camera.onFrame = { r.push($0) }
        camera.onPhoto = { [weak self] pb, pos in self?.process(pb, pos) }
    }

    private func process(_ pb: CVPixelBuffer, _ pos: AVCaptureDevice.Position) {
        DispatchQueue.main.async {
            let look = Presets.all[self.presetIndex]
            var p = look.params
            p.crop = Float(1 / self.zoom)
            p.orient = pos == .front ? 2 : 1
            if !self.flash { p.flash = 0 }
            let ds = self.dateStamp, number = self.shots + 1
            let under = self.first
            let isFirst = self.multi && under == nil
            self.work.async {
                guard let cg = self.renderer.renderStill(pb, params: p, square: look.square) else { return }
                let out = PhotoSaver.save(cg, orientation: pos == .front ? .leftMirrored : .right,
                                          dateStamp: ds && !isFirst && look.frame == .none, under: under, keep: !isFirst,
                                          frame: look.frame, number: number, showDate: ds)
                DispatchQueue.main.async {
                    if isFirst { self.first = out; return }
                    self.first = nil
                    self.thumb = out
                    self.shots += 1
                }
            }
        }
    }
}

enum PhotoSaver {
    private static func render(_ size: CGSize, _ draw: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.preferredRange = .standard   // sRGB 8-bit, jangan P3 biar warna nggak meleset
        return UIGraphicsImageRenderer(size: size, format: fmt).image(actions: draw)
    }

    private static func text(_ t: String, _ font: UIFont, _ color: UIColor, at p: CGPoint) {
        (t as NSString).draw(at: p, withAttributes: [.font: font, .foregroundColor: color])
    }

    static func save(_ cg: CGImage, orientation: UIImage.Orientation, dateStamp: Bool, under: UIImage?,
                     keep: Bool, frame: FrameStyle, number: Int, showDate: Bool) -> UIImage {
        let img = UIImage(cgImage: cg, scale: 1, orientation: orientation)
        let size = img.size, w = size.width
        let df = DateFormatter()
        df.dateFormat = "''yy MM dd"
        let date = df.string(from: Date())
        let orange = UIColor(red: 1, green: 0.6, blue: 0.2, alpha: 0.95)

        var out = render(size) { _ in
            img.draw(at: .zero)
            under?.draw(in: CGRect(origin: .zero, size: size), blendMode: .screen, alpha: 0.7)
            if dateStamp {
                let font = UIFont.monospacedDigitSystemFont(ofSize: w * 0.045, weight: .bold)
                text(date, font, orange, at: CGPoint(x: w * 0.64, y: size.height - w * 0.11))
            }
        }
        if keep && frame != .none {
            let photo = out
            let side = w * (frame == .instant ? 0.065 : 0.07)
            let top = side
            let bottom = w * (frame == .instant ? 0.26 : 0.07)
            let full = CGSize(width: w + side * 2, height: size.height + top + bottom)
            out = render(full) { c in
                (frame == .instant ? UIColor(red: 0.96, green: 0.95, blue: 0.91, alpha: 1) : .black).setFill()
                c.fill(CGRect(origin: .zero, size: full))
                photo.draw(at: CGPoint(x: side, y: top))
                if frame == .instant {
                    guard showDate else { return }
                    let font = UIFont(name: "Noteworthy-Light", size: w * 0.07) ?? .systemFont(ofSize: w * 0.07)
                    text(date, font, .darkGray, at: CGPoint(x: side * 1.5, y: size.height + top + w * 0.07))
                } else {
                    let font = UIFont.monospacedSystemFont(ofSize: w * 0.028, weight: .semibold)
                    text("GLIMFILM 400   ▸ \(number)A", font, orange, at: CGPoint(x: side, y: w * 0.018))
                    text("\(number)   SAFETY FILM", font, orange, at: CGPoint(x: side, y: full.height - w * 0.052))
                }
            }
        }
        if keep { writeToLibrary(out) }
        return out
    }

    /// JPEG kualitas tinggi + EXIF tanggal, disimpan lewat PHPhotoLibrary
    private static func writeToLibrary(_ img: UIImage) {
        guard let cg = img.cgImage else { return }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return }
        let df = DateFormatter()
        df.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.97,
            kCGImagePropertyOrientation: 1,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: df.string(from: Date())],
        ]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return }
        let jpeg = data as Data
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: jpeg, options: nil)
            }, completionHandler: nil)
        }
    }
}

struct MetalPreview: UIViewRepresentable {
    let renderer: Renderer
    var isBackdrop = false
    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: renderer.device)
        v.framebufferOnly = false
        v.colorPixelFormat = .bgra8Unorm
        v.preferredFramesPerSecond = 30
        v.delegate = renderer
        if isBackdrop {
            v.autoResizeDrawable = false
            v.drawableSize = CGSize(width: 90, height: 195)
        }
        return v
    }
    func updateUIView(_ uiView: MTKView, context: Context) {}
}

