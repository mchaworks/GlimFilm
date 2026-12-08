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
    @State private var pinchStart: CGFloat?
    @State private var focusBox: CGPoint?
    @State private var focusScale: CGFloat = 1
    @State private var focusID = UUID()

    private var look: Preset { Presets.all[m.presetIndex] }
    private let amber = Color(hex: 0xFF9A3C)
    var body: some View {
        GeometryReader { g in
            // ukuran preview: 76% lebar layar, rasio 2:3
            let w = min(g.size.width * 0.76, (g.size.height - 200) / 1.5)
            VStack(spacing: 0) {
                Spacer(minLength: 0).frame(maxHeight: 56)
                finder(w)
                topBar.frame(width: w + 24, height: 52)
                bottomBar.padding(.horizontal, 32).frame(maxHeight: .infinity)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .onAppear { m.camera.start() }
        .sheet(isPresented: $showRoll) { roll }
    }

    // satu gaya buat semua tombol
    private func tool(_ icon: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .frame(width: 40, height: 40)
                .foregroundColor(on ? amber : .white)
        }
        .frame(maxWidth: .infinity)
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            tool(m.flash ? "bolt.fill" : "bolt.slash", on: m.flash) { m.flash.toggle() }
            tool(m.timer == 0 ? "timer" : "\(m.timer).circle", on: m.timer > 0) {
                m.timer = m.timer == 0 ? 3 : m.timer == 3 ? 10 : 0
            }
            tool(m.ev == 0 ? "plusminus" : m.ev > 0 ? "sun.max" : "sun.min", on: m.ev != 0) {
                m.ev = m.ev == 1 ? -1 : m.ev + 1
            }
            tool("calendar", on: m.dateStamp) { m.dateStamp.toggle() }
            tool("square.on.square", on: m.multi) { m.multi.toggle() }
            tool("arrow.triangle.2.circlepath") { m.camera.flip(); m.ev = 0; m.zoom = 1 }
        }
    }

    private var caption: String {
        if m.first != nil { return "ambil foto kedua" }
        return look.name
    }

    private func finder(_ w: CGFloat) -> some View {
        let h = w * 1.5
        return ZStack {
            MetalPreview(renderer: m.renderer)
            if look.square || m.zoom > 1.01 {
                let bw = w / m.zoom
                let bh = (look.square ? w : h) / m.zoom
                ZStack {
                    Color.black.opacity(0.45)
                    RoundedRectangle(cornerRadius: 14).frame(width: bw, height: bh)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                    .frame(width: bw, height: bh)
                Text("\(Int((24 * m.zoom).rounded()))mm")
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                    .offset(y: max(-h / 2 + 12, -bh / 2 - 10))
            }
            VStack(alignment: .trailing, spacing: 8) {
                Spacer()
                if m.dateStamp {
                    Text(Date(), formatter: Self.stamp)
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundColor(amber).shadow(color: .orange, radius: 4)
                }
                Button { m.zoom = 1 } label: {
                    Text(caption).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .frame(maxWidth: .infinity)
            }
            .padding(12)
            if let p = focusBox {
                RoundedRectangle(cornerRadius: 4).stroke(amber, lineWidth: 1.5)
                    .frame(width: 64, height: 64).scaleEffect(focusScale)
                    .position(x: p.x, y: p.y).allowsHitTesting(false)
            }
            if countdown > 0 { Text("\(countdown)").font(.system(size: 96, weight: .semibold)).foregroundColor(.white) }
            Color.white.opacity(blink ? 0.8 : 0).allowsHitTesting(false)
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .gesture(MagnificationGesture()
            .onChanged { v in
                let start = pinchStart ?? m.zoom
                pinchStart = start
                m.zoom = max(1, min(4, start * v))
            }
            .onEnded { _ in pinchStart = nil })
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onEnded { v in
                // dianggap tap kalau jari nyaris tidak bergeser dan bukan lagi pinch
                guard pinchStart == nil, abs(v.translation.width) < 10, abs(v.translation.height) < 10 else { return }
                tapFocus(v.location, w, h)
            })
    }

    private func tapFocus(_ loc: CGPoint, _ w: CGFloat, _ h: CGFloat) {
        guard loc.x >= 0, loc.y >= 0, loc.x <= w, loc.y <= h else { return }
        m.camera.focus(at: CGPoint(x: loc.x / w, y: loc.y / h))
        focusBox = loc
        focusScale = 1.4
        withAnimation(.easeOut(duration: 0.2)) { focusScale = 1 }
        let id = UUID()
        focusID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if focusID == id { withAnimation(.easeOut(duration: 0.3)) { focusBox = nil } }
        }
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "''yy MM dd"; return f
    }()

    private var bottomBar: some View {
        HStack {
            Button {
                if let u = URL(string: "photos-redirect://") { UIApplication.shared.open(u) }
            } label: {
                ZStack {
                    Color.white.opacity(0.12)
                    if let t = m.thumb { Image(uiImage: t).resizable().scaledToFill() }
                    else { Image(systemName: "photo").foregroundColor(.white) }
                }
                .frame(width: 52, height: 52).clipShape(Circle())
            }
            Spacer()
            Button(action: shoot) {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 3).frame(width: 74, height: 74)
                    Circle().fill(Color.white).frame(width: 62, height: 62).scaleEffect(busy ? 0.86 : 1)
                }
            }
            Spacer()
            Button { showRoll = true } label: {
                VStack(spacing: 1) {
                    Text("\(max(0, 36 - m.shots))").font(.system(size: 17, weight: .bold))
                    Text("FILM").font(.system(size: 9, weight: .semibold))
                }
                .foregroundColor(look.darkInk ? .black : .white)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color(hex: look.color)))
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
