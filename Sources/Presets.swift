import Foundation

enum FrameStyle { case none, instant, negative }

struct Preset {
    let name: String, iso: String, note: String
    let color: UInt
    var darkInk = true
    var frame = FrameStyle.none
    var params = FilmParams()
    var square: Bool { frame == .instant }
}

enum Presets {
    private static func make(_ p: Preset, _ f: (inout FilmParams) -> Void) -> Preset {
        var out = p
        f(&out.params)
        return out
    }

    static let all: [Preset] = [
        make(Preset(name: "Pantai 98", iso: "400", note: "Disposable: hangat, bocor cahaya, flash nampol", color: 0xF2B705)) {
            $0.warmth = 0.4; $0.contrast = 1.12; $0.saturation = 1.18; $0.curve = 0.5
            $0.grain = 0.45; $0.vignette = 0.5; $0.halation = 0.4; $0.chroma = 0.7; $0.soft = 0.25
            $0.leak = 0.8; $0.dust = 0.35; $0.flash = 1
            $0.shadowTone = [-0.03, 0.04, 0.01, 0]; $0.lightTone = [0.06, 0.02, -0.05, 0]
        },
        make(Preset(name: "Digicam 04", iso: "CCD", note: "Pocket CCD: tajam, dingin, highlight mekar", color: 0xC9D3E0)) {
            $0.exposure = 0.12; $0.warmth = -0.12; $0.contrast = 1.18; $0.saturation = 1.22
            $0.halation = 0.15; $0.chroma = 0.35; $0.digi = 1; $0.grain = 0.12; $0.flash = 1
            $0.shadowTone = [-0.02, 0, 0.05, 0]; $0.lightTone = [0.02, 0, 0.03, 0]
        },
        make(Preset(name: "Instan SQ", iso: "600", note: "Kotak, creamy, lembut, frame putih", color: 0xE8DCC6, frame: .instant)) {
            $0.exposure = 0.1; $0.contrast = 0.94; $0.saturation = 0.86; $0.fade = 0.3
            $0.curve = 0.35; $0.soft = 0.55; $0.grain = 0.2; $0.vignette = 0.3
            $0.shadowTone = [0, 0.02, 0.07, 0]; $0.lightTone = [0.06, 0.03, -0.04, 0]
        },
        make(Preset(name: "Neon 800T", iso: "800", note: "Malam sinematik: teal, halo merah", color: 0x5B4BE0, darkInk: false)) {
            $0.warmth = -0.45; $0.contrast = 1.12; $0.saturation = 1.12; $0.curve = 0.4
            $0.halation = 1.2; $0.grain = 0.6; $0.vignette = 0.4; $0.chroma = 0.5; $0.soft = 0.15
            $0.shadowTone = [-0.05, 0.03, 0.07, 0]; $0.lightTone = [0.07, -0.01, 0.01, 0]
        },
        make(Preset(name: "Noir 400", iso: "400", note: "B&W keras, debu, pinggiran negatif", color: 0x3A3A3C, darkInk: false, frame: .negative)) {
            $0.mono = 1; $0.contrast = 1.2; $0.curve = 0.8; $0.grain = 0.8
            $0.vignette = 0.55; $0.dust = 0.7; $0.halation = 0.2
        },
        Preset(name: "Clean", iso: "RAW", note: "Tanpa efek", color: 0xD1D1D6),
    ]
}
