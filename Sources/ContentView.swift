import SwiftUI
import UIKit

private extension Color {
    init(hex: UInt) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct ContentView: View {
    @StateObject private var m = CamModel()
    @State private var blink = false
    @State private var showRoll = false
    @State private var countdown = 0
    @State private var busy = false

    private var look: Preset { Presets.all[m.presetIndex] }
    private let amber = Color(hex: 0xFF9A3C)
    private var status: String {
        if m.first != nil { return "ambil foto kedua" }
        if m.shots >= 36 { return "rol habis · tap shutter buat ganti" }
        return "\(36 - m.shots) tersisa"
    }

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width / 390, g.size.height / 844)
            VStack(spacing: 0) {
                finder(k).padding(.top, 20 * k)
                tools.padding(.top, 20 * k)
                Spacer(minLength: 8)
                mainRow.padding(.horizontal, 36 * k)
                Text(status)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
                    .padding(.vertical, 14 * k)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .background(
            ZStack {
                MetalPreview(renderer: m.renderer, isBackdrop: true)
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.35)
            }
            .ignoresSafeArea()
        )
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .onAppear { m.camera.start() }
        .sheet(isPresented: $showRoll) { roll }
    }

    private func finder(_ k: CGFloat) -> some View {
        let w = 362 * k, h = w * 4 / 3
        return ZStack {
            MetalPreview(renderer: m.renderer)
            if m.zoom > 0 || look.square {
                // gelapin area di luar frame
                ZStack {
                    Color.black.opacity(0.38)
                    RoundedRectangle(cornerRadius: 20).frame(width: w * m.crop, height: (look.square ? w : h) * m.crop)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                    .frame(width: w * m.crop, height: (look.square ? w : h) * m.crop)
            }
            if m.dateStamp {
                Text(Date(), formatter: Self.stamp)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundColor(amber).shadow(color: .orange, radius: 4)
                    .padding(.trailing, 16).padding(.bottom, 29)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            VStack {
                Button { m.presetIndex = (m.presetIndex + 1) % Presets.all.count } label: {
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: look.color)).frame(width: 10, height: 10)
                        Text(look.name)
                    }
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                Spacer()
                HStack(spacing: 2) {
                    Button { m.zoom = (m.zoom + 1) % m.focals.count } label: {
                        Text("\(m.focals[m.zoom])mm").padding(.horizontal, 10).frame(height: 32)
                            .background(Capsule().fill(Color.white)).foregroundColor(.black)
                    }
                    Button { m.ev = m.ev == 1 ? -1 : m.ev + 1 } label: {
                        Text(m.ev == 0 ? "±0" : m.ev > 0 ? "+1" : "−1").frame(width: 44, height: 32)
                    }
                    Button { m.dateStamp.toggle() } label: {
                        Text("Date").frame(width: 48, height: 32)
                            .foregroundColor(m.dateStamp ? amber : .white.opacity(0.6))
                    }
                }
                .padding(4).background(.ultraThinMaterial, in: Capsule())
            }
            .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            .padding(12)
            if countdown > 0 { Text("\(countdown)").font(.system(size: 96, weight: .semibold)).foregroundColor(.white) }
            Color.white.opacity(blink ? 0.8 : 0).allowsHitTesting(false)
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 25, y: 20)
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "''yy MM dd"; return f
    }()

    private func tool(_ icon: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18))
                .frame(width: 44, height: 40)
                .background(Capsule().fill(on ? Color(hex: 0xFFD60A) : .clear))
                .foregroundColor(on ? .black : .white)
        }
    }

    private var tools: some View {
        HStack(spacing: 4) {
            tool("bolt", on: m.flash) { m.flash.toggle() }
            tool(m.timer == 0 ? "timer" : "\(m.timer).circle", on: m.timer > 0) {
                m.timer = m.timer == 0 ? 3 : m.timer == 3 ? 10 : 0
            }
            tool("square.on.square", on: m.multi) { m.multi.toggle() }
            tool("arrow.triangle.2.circlepath") { m.camera.flip(); m.ev = 0 }
        }
        .padding(.horizontal, 6).frame(height: 48)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var mainRow: some View {
        HStack {
            Button {
                if let u = URL(string: "photos-redirect://") { UIApplication.shared.open(u) }
            } label: {
                ZStack {
                    Color.white.opacity(0.12)
                    if let t = m.thumb { Image(uiImage: t).resizable().scaledToFill() }
                    else { Image(systemName: "photo").foregroundColor(.white) }
                }
                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 16))
            }
            Spacer()
            Button(action: shoot) {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 3).frame(width: 77, height: 77)
                    Circle().fill(Color.white).frame(width: 66, height: 66).scaleEffect(busy ? 0.86 : 1)
                }
            }
            Spacer()
            Button { showRoll = true } label: {
                VStack(spacing: 3) {
                    Text(look.iso).font(.system(size: 15, weight: .semibold))
                    Text("ISO").font(.system(size: 9, weight: .medium))
                }
                .foregroundColor(look.darkInk ? .black : .white)
                .frame(width: 56, height: 56)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: look.color)))
            }
        }
    }

    private var roll: some View {
        NavigationView {
            List(Presets.all.indices, id: \.self) { i in
                let p = Presets.all[i]
                Button { m.presetIndex = i; showRoll = false } label: {
                    HStack(spacing: 14) {
                        Text(p.iso).font(.system(size: 13, weight: .bold))
                            .foregroundColor(p.darkInk ? .black : .white)
                            .frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: p.color)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.name).font(.headline)
                            Text(p.note).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if i == m.presetIndex { Image(systemName: "checkmark").foregroundColor(amber) }
                    }
                    .foregroundColor(.primary)
                }
            }
            .navigationTitle("Rol Film")
        }
        .preferredColorScheme(.dark)
    }

    private func shoot() {
        guard !busy else { return }
        if m.shots >= 36 { m.shots = 0; return }
        busy = true
        tick(m.timer)
    }

    private func tick(_ n: Int) {
        countdown = n
        if n > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { tick(n - 1) }
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        m.camera.capture(flash: m.flash)
        blink = true
        withAnimation(.easeOut(duration: 0.25)) { blink = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { busy = false }
    }
}
