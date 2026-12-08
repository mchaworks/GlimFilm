import SwiftUI
import UIKit

private extension Color {
    init(hex: UInt) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let cream = Color(hex: 0xEDE4D3)
    static let amber = Color(hex: 0xE3A24B)
    static let ink = Color(hex: 0x0E0D0C)
    static let stamp = Color(hex: 0xFF9A3C)
}

struct ContentView: View {
    @StateObject private var m = CamModel()
    @State private var blink = false
    @State private var dockOpen = true
    @State private var dockClose: DispatchWorkItem?
    @State private var countdown = 0
    @State private var busy = false
    @State private var pinchStart: CGFloat?
    @State private var focusBox: CGPoint?
    @State private var focusScale: CGFloat = 1
    @State private var focusID = UUID()

    private var look: Preset { Presets.all[m.presetIndex] }
    private let ease = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.5)

    var body: some View {
        GeometryReader { g in
            // viewfinder 2:3, 72% lebar layar (iPhone 7: 375x667 -> 270x405)
            let w = min(g.size.width * 0.72, (g.size.height - 230) / 1.5)
            VStack(spacing: 0) {
                Text("GLIMFILM")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .kerning(3)
                    .foregroundColor(Color.cream.opacity(0.5))
                    .frame(height: 30)
                finder(w)
                topBar.frame(width: w + 24, height: 44).padding(.top, 6)
                shutterRow.frame(width: w + 24).frame(maxHeight: .infinity)
                dockArea.padding(.bottom, 10)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .background(Color.ink.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .onAppear {
            m.camera.start()
            scheduleDockClose(after: 3.2)
        }
    }

    // MARK: - Kontrol atas (5 ikon)

    private func tool(_ icon: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .frame(width: 44, height: 40)
                .foregroundColor(on ? Color.amber : Color.cream.opacity(0.62))
                .overlay(Circle().fill(Color.amber).frame(width: 3, height: 3).opacity(on ? 1 : 0).offset(y: 16))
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
        }
    }

    // MARK: - Viewfinder

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .kerning(2)
            .foregroundColor(c)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(Capsule().fill(Color.black.opacity(0.45)))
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
            }
            CornerMarks().stroke(Color.cream.opacity(0.85), lineWidth: 1).allowsHitTesting(false)
            Circle().stroke(Color.cream.opacity(0.7), lineWidth: 0.5).frame(width: 16, height: 16)
                .allowsHitTesting(false)
            VStack(spacing: 6) {
                if m.first != nil { badge("FOTO KEDUA", .amber) }
                if m.zoom > 1.01 {
                    Button { m.zoom = 1 } label: { badge("\(Int((28 * m.zoom).rounded()))MM", .cream) }
                }
                Spacer()
                HStack(alignment: .bottom) {
                    Text("ISO \(look.iso)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.9))
                    Spacer()
                    if m.dateStamp {
                        Text(Date(), formatter: Self.stamp)
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundColor(Color.stamp).shadow(color: .orange, radius: 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
            if let p = focusBox {
                RoundedRectangle(cornerRadius: 4).stroke(Color.amber, lineWidth: 1.5)
                    .frame(width: 64, height: 64).scaleEffect(focusScale)
                    .position(x: p.x, y: p.y).allowsHitTesting(false)
            }
            if countdown > 0 {
                Text("\(countdown)").font(.system(size: 96, weight: .semibold)).foregroundColor(.white)
            }
            Color.white.opacity(blink ? 0.8 : 0).allowsHitTesting(false)
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 2))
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

    // MARK: - Baris shutter

    private var shutterRow: some View {
        HStack {
            Button {
                if let u = URL(string: "photos-redirect://") { UIApplication.shared.open(u) }
            } label: {
                ZStack {
                    if let t = m.thumb { Image(uiImage: t).resizable().scaledToFill() }
                    else { Image(systemName: "photo").font(.system(size: 16)).foregroundColor(Color.cream.opacity(0.7)) }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.cream.opacity(0.35), lineWidth: 0.5))
            }
            Spacer()
            Button(action: shoot) {
                ZStack {
                    Circle().stroke(Color.cream.opacity(0.9), lineWidth: 1).frame(width: 72, height: 72)
                    Circle().fill(Color.cream).frame(width: 58, height: 58).scaleEffect(busy ? 0.86 : 1)
                }
            }
            Spacer()
            Button {
                m.camera.flip(); m.ev = 0; m.zoom = 1
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 16))
                    .foregroundColor(Color.cream.opacity(0.7))
                    .frame(width: 40, height: 40)
                    .overlay(Circle().stroke(Color.cream.opacity(0.35), lineWidth: 0.5))
            }
        }
    }

    private func shoot() {
        guard !busy else { return }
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

    // MARK: - Dial filter (bisa dibuka / diringkas)

    private var dockArea: some View {
        ZStack(alignment: .top) {
            if dockOpen {
                VStack(spacing: 4) {
                    Button { collapseDock() } label: {
                        Capsule().fill(Color.cream.opacity(0.3)).frame(width: 24, height: 3)
                            .frame(width: 60, height: 14).contentShape(Rectangle())
                    }
                    FilmDial(presets: Presets.all, selected: m.presetIndex,
                             onSelect: { m.presetIndex = $0 },
                             onBegin: { dockClose?.cancel() },
                             onEnd: { scheduleDockClose() },
                             onCollapse: { collapseDock() })
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                Button { openDock() } label: {
                    HStack(spacing: 7) {
                        Circle().fill(Color(hex: look.color)).frame(width: 12, height: 12)
                        Text(look.iso)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .kerning(1.8)
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(Color.cream.opacity(0.6))
                    }
                    .foregroundColor(Color.cream)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Capsule().fill(Color.cream.opacity(0.07)))
                    .overlay(Capsule().stroke(Color.cream.opacity(0.25), lineWidth: 0.5))
                }
                .padding(.top, 18)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { v in
            if !dockOpen, v.translation.height < -16 { openDock() }
        })
    }

    private func openDock() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(ease) { dockOpen = true }
        scheduleDockClose()
    }

    private func collapseDock() {
        dockClose?.cancel()
        withAnimation(ease) { dockOpen = false }
    }

    private func scheduleDockClose(after: Double = 3.2) {
        dockClose?.cancel()
        let w = DispatchWorkItem { collapseDock() }
        dockClose = w
        DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: w)
    }
}

// MARK: - Tanda sudut viewfinder

struct CornerMarks: Shape {
    var inset: CGFloat = 9
    var len: CGFloat = 10
    func path(in r: CGRect) -> Path {
        var p = Path()
        let x0 = r.minX + inset, x1 = r.maxX - inset
        let y0 = r.minY + inset, y1 = r.maxY - inset
        p.move(to: CGPoint(x: x0, y: y0 + len)); p.addLine(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x0 + len, y: y0))
        p.move(to: CGPoint(x: x1 - len, y: y0)); p.addLine(to: CGPoint(x: x1, y: y0)); p.addLine(to: CGPoint(x: x1, y: y0 + len))
        p.move(to: CGPoint(x: x0, y: y1 - len)); p.addLine(to: CGPoint(x: x0, y: y1)); p.addLine(to: CGPoint(x: x0 + len, y: y1))
        p.move(to: CGPoint(x: x1 - len, y: y1)); p.addLine(to: CGPoint(x: x1, y: y1)); p.addLine(to: CGPoint(x: x1, y: y1 - len))
        return p
    }
}

// MARK: - Strip titik filter
// Animatable: pos ikut diinterpolasi tiap frame, jadi skala/opacity/offset mengikuti fisika pegas dengan mulus.

struct DialStrip: View, Animatable {
    var pos: CGFloat
    let colors: [Color]
    let spacing: CGFloat

    var animatableData: CGFloat {
        get { pos }
        set { pos = newValue }
    }

    var body: some View {
        ZStack {
            ForEach(0..<max(colors.count - 1, 0), id: \.self) { j in
                let x = CGFloat(j) + 0.5
                let d = abs(x - pos)
                Rectangle().fill(Color.cream.opacity(0.35)).frame(width: 1, height: 7)
                    .opacity(Double(max(0, 0.9 - d * 0.35)))
                    .offset(x: (x - pos) * spacing)
            }
            ForEach(colors.indices, id: \.self) { i in
                let d = abs(CGFloat(i) - pos)
                Circle().fill(colors[i]).frame(width: 24, height: 24)
                    .scaleEffect(0.62 + 0.62 * max(0, 1 - d))
                    .opacity(Double(max(0.12, 1 - d * 0.3)))
                    .offset(x: (CGFloat(i) - pos) * spacing)
            }
        }
    }
}

// MARK: - Dial

struct FilmDial: View {
    let presets: [Preset]
    let selected: Int
    var onSelect: (Int) -> Void
    var onBegin: () -> Void
    var onEnd: () -> Void
    var onCollapse: () -> Void

    @State private var pos: CGFloat = 0
    @State private var startPos: CGFloat?
    @State private var live = 0
    @State private var axis: Axis?
    private let spacing: CGFloat = 50
    private let haptic = UISelectionFeedbackGenerator()
    private let spring = Animation.interpolatingSpring(stiffness: 170, damping: 22)

    private var hi: CGFloat { CGFloat(presets.count - 1) }

    var body: some View {
        ZStack {
            DialStrip(pos: pos, colors: presets.map { Color(hex: $0.color) }, spacing: spacing)
            Circle().stroke(Color.amber, lineWidth: 1).frame(width: 42, height: 42).allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .clipped()
        .contentShape(Rectangle())
        .overlay(
            ZStack {
                ForEach(presets.indices, id: \.self) { i in
                    Color.clear.frame(width: spacing, height: 56)
                        .contentShape(Rectangle())
                        .offset(x: (CGFloat(i) - pos) * spacing)
                        .onTapGesture { snap(to: i) }
                }
            }
        )
        .gesture(drag)
        .onAppear {
            pos = CGFloat(selected)
            live = min(max(selected, 0), presets.count - 1)
            haptic.prepare()
        }
    }

    private func snap(to i: Int) {
        onBegin()
        withAnimation(spring) { pos = CGFloat(i) }
        if i != live { live = i; haptic.selectionChanged(); onSelect(i) }
        onEnd()
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in
                if axis == nil {
                    axis = abs(v.translation.width) > abs(v.translation.height) ? .horizontal : .vertical
                    startPos = pos
                    onBegin()
                }
                guard axis == .horizontal else { return }
                var p = (startPos ?? pos) - v.translation.width / spacing
                // tarikan karet di ujung
                if p < 0 { p *= 0.35 } else if p > hi { p = hi + (p - hi) * 0.35 }
                var tr = Transaction()
                tr.disablesAnimations = true
                withTransaction(tr) { pos = p }
                let li = Int(min(max(p, 0), hi).rounded())
                if li != live { live = li; haptic.selectionChanged(); onSelect(li) }
            }
            .onEnded { v in
                if axis == .horizontal {
                    let proj = (startPos ?? pos) - v.predictedEndTranslation.width / spacing * 0.5
                    let target = min(max(proj.rounded(), 0), hi)
                    withAnimation(spring) { pos = target }
                    let t = Int(target)
                    if t != live { live = t; haptic.selectionChanged(); onSelect(t) }
                    onEnd()
                } else if v.translation.height > 26 || v.predictedEndTranslation.height > 90 {
                    onCollapse()
                } else {
                    onEnd()
                }
                axis = nil
                startPos = nil
            }
    }
}
