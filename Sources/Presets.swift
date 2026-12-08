import Foundation

enum FrameStyle { case none, instant, negative }

struct Preset {
    let name: String, iso: String, note: String
    let color: UInt
    var symbol = "circle"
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


    /// Parameter ala artikel (skala -100...+100, grain/vignette/fade/bloom 0...100) -> FilmParams
    private static func article(_ p: inout FilmParams, temp: Float, tint: Float, contrast: Float, sat: Float,
                                highlights: Float, shadows: Float, blacks: Float,
                                grain: Float, vignette: Float, fade: Float, bloom: Float) {
        p.warmth = temp / 100 * 3.5
        p.tint = tint / 100 * 3.5
        p.contrast = 1 + contrast / 100
        p.saturation = 1 + sat / 100 * 1.25
        p.highlights = highlights / 100
        p.shadows = shadows / 100
        p.blacks = blacks / 100 * 2
        p.grain = grain / 100 * 2.5
        p.vignette = vignette / 100 * 3.5
        p.fade = fade / 100 * 1.5
        p.bloom = bloom / 100 * 4
    }

    private static func deg(_ d: Float) -> Float { d / 360 }

    static let all: [Preset] = [
        // ---- 3 preset dari artikel ----
        make(Preset(name: "Gold 200", iso: "200", note: "Kodak Gold: hangat, kuning dominan, hijau kalem", color: 0xFFD21F, symbol: "sun.max.fill")) {
            Presets.article(&$0, temp: 12, tint: 4, contrast: 8, sat: 7, highlights: -25, shadows: 12,
                            blacks: -5, grain: 18, vignette: 12, fade: 8, bloom: 8)
            $0.curve = 0.25; $0.halation = 0.2; $0.soft = 0.1; $0.chroma = 0.2
            $0.grainSize = 1.0; $0.grainColor = 0.3
            //                 red    yellow green  cyan | blue   magenta
            $0.hueSat0 = [0.05, 0.18, -0.15, 0]; $0.hueSat1 = [-0.05, 0, 0, 0]
            $0.hueShift0 = [0, Presets.deg(-3), Presets.deg(-10), 0]       // hijau condong kuning
            $0.hueShift1 = [Presets.deg(-10), 0, 0, 0]                       // biru agak cyan
            $0.shadowTone = [0.01, 0.005, -0.01, 0]; $0.lightTone = [0.03, 0.015, -0.03, 0]
        },
        make(Preset(name: "Portra Soft", iso: "400", note: "Lembut, skin tone hangat, highlight halus", color: 0xF1B9A0, symbol: "person.fill")) {
            Presets.article(&$0, temp: 6, tint: 5, contrast: -12, sat: -8, highlights: -35, shadows: 22,
                            blacks: 8, grain: 12, vignette: 8, fade: 12, bloom: 10)
            $0.curve = 0.1; $0.halation = 0.15; $0.soft = 0.3; $0.chroma = 0.1
            $0.grainSize = 0.7; $0.grainColor = 0.15
            $0.hueSat0 = [0.06, 0.04, -0.18, -0.10]; $0.hueSat1 = [-0.15, -0.05, 0, 0]
            $0.hueShift0 = [0, 0, Presets.deg(-6), 0]
            $0.shadowTone = [0, 0.01, 0.015, 0]; $0.lightTone = [0.035, 0.015, -0.02, 0]
        },
        make(Preset(name: "Superia 400", iso: "400", note: "Fuji: hijau khas, cyan shadow, warna hidup", color: 0x2E9E5B, symbol: "leaf.fill", darkInk: false)) {
            Presets.article(&$0, temp: -4, tint: -5, contrast: 12, sat: 10, highlights: -20, shadows: -8,
                            blacks: -10, grain: 20, vignette: 14, fade: 4, bloom: 5)
            $0.curve = 0.35; $0.halation = 0.25; $0.soft = 0.1; $0.chroma = 0.35
            $0.grainSize = 1.15; $0.grainColor = 0.5
            $0.hueSat0 = [0.05, 0, 0.06, 0.04]; $0.hueSat1 = [0.06, 0, 0, 0]
            $0.hueShift0 = [0, 0, Presets.deg(8), 0]                         // hijau condong teal
            $0.shadowTone = [-0.02, 0.012, 0.03, 0]; $0.lightTone = [0.01, 0.012, 0, 0]
        },
        // ---- preset lama ----
        make(Preset(name: "Pantai 98", iso: "400", note: "Disposable: hangat, bocor cahaya, flash nampol", color: 0xF2B705, symbol: "bolt.fill")) {
            $0.warmth = 0.4; $0.contrast = 1.12; $0.saturation = 1.18; $0.curve = 0.5
            $0.grain = 0.45; $0.vignette = 0.5; $0.halation = 0.4; $0.chroma = 0.7; $0.soft = 0.25
            $0.leak = 0.8; $0.dust = 0.35; $0.flash = 1
            $0.shadowTone = [-0.03, 0.04, 0.01, 0]; $0.lightTone = [0.06, 0.02, -0.05, 0]
        },
        make(Preset(name: "Digicam 04", iso: "CCD", note: "Pocket CCD: tajam, dingin, highlight mekar", color: 0xC9D3E0, symbol: "camera.fill")) {
            $0.exposure = 0.12; $0.warmth = -0.12; $0.contrast = 1.18; $0.saturation = 1.22
            $0.halation = 0.15; $0.chroma = 0.35; $0.digi = 1; $0.grain = 0.12; $0.flash = 1
            $0.shadowTone = [-0.02, 0, 0.05, 0]; $0.lightTone = [0.02, 0, 0.03, 0]
        },
        make(Preset(name: "Instan SQ", iso: "600", note: "Kotak, creamy, lembut, frame putih", color: 0xE8DCC6, symbol: "photo.fill", frame: .instant)) {
            $0.exposure = 0.1; $0.contrast = 0.94; $0.saturation = 0.86; $0.fade = 0.3
            $0.curve = 0.35; $0.soft = 0.55; $0.grain = 0.2; $0.vignette = 0.3
            $0.shadowTone = [0, 0.02, 0.07, 0]; $0.lightTone = [0.06, 0.03, -0.04, 0]
        },
        make(Preset(name: "Neon 800T", iso: "800", note: "Malam sinematik: teal, halo merah", color: 0x5B4BE0, symbol: "moon.stars.fill", darkInk: false)) {
            $0.warmth = -0.45; $0.contrast = 1.12; $0.saturation = 1.12; $0.curve = 0.4
            $0.halation = 1.2; $0.grain = 0.6; $0.vignette = 0.4; $0.chroma = 0.5; $0.soft = 0.15
            $0.shadowTone = [-0.05, 0.03, 0.07, 0]; $0.lightTone = [0.07, -0.01, 0.01, 0]
        },
        make(Preset(name: "Noir 400", iso: "400", note: "B&W keras, debu, pinggiran negatif", color: 0x3A3A3C, symbol: "circle.lefthalf.filled", darkInk: false, frame: .negative)) {
            $0.mono = 1; $0.contrast = 1.2; $0.curve = 0.8; $0.grain = 0.8
            $0.vignette = 0.55; $0.dust = 0.7; $0.halation = 0.2
        },
        Preset(name: "Clean", iso: "RAW", note: "Tanpa efek", color: 0xD1D1D6),
    ]
}
