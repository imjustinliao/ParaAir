import SwiftUI

/// ParaAir's signature: the paper airplane over a quiet valley. The weather is the drive's state (clear sage when it is
/// well, an amber dawn when it needs something, mist while nothing is connected), and the plane flies higher, with a
/// trail, once the drive is connected. Light mode is day, dark mode is night.
///
/// The valley is drawn once for its size and mood and then left alone: nothing in it loops, blurs or follows the clock.
/// Only the plane moves, by its transform, when it arrives and when the state changes.
struct AirScene: View {
    enum Mood: Equatable { case calm, good, attention, problem }

    let mood: Mood
    /// A small tile shows the plane alone over the hills: no trail, trees or flight.
    var tile = false
    /// The plane's width as a share of the scene's height.
    var planeShare: CGFloat = 0.3
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.airAmbientMotion) private var ambient

    private var flies: Bool { !tile && ambient && !reduceMotion }
    private var landed: Bool { arrived || !flies }
    /// How far down the scene the plane flies: high once connected, low over the hills while it waits.
    private var altitude: CGFloat { tile || mood == .good ? 0.47 : 0.53 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size, plane = size.height * planeShare
            ZStack {
                AirValley(mood: mood, detailed: !tile)
                    .id(mood)
                    .transition(.opacity)
                ZStack {
                    if !tile {
                        AirTrail()
                            .fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.75)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: plane * 2.6, height: plane * 0.7)
                            .offset(x: -plane * 1.45, y: plane * 0.52)
                            .opacity(mood == .good && landed ? 1 : 0)
                    }
                    AirPaperPlane()
                        .frame(width: plane, height: plane)
                        .shadow(color: .black.opacity(0.22), radius: plane * 0.12, y: plane * 0.14)
                }
                .position(x: size.width / 2, y: size.height * altitude)
                .offset(x: landed ? 0 : -size.width * 0.32, y: landed ? 0 : size.height * 0.2)
                .opacity(landed ? 1 : 0)
            }
        }
        .airAnimation(.smooth(duration: 0.7), value: mood)
        .onAppear {
            guard flies else { arrived = true; return }
            withAnimation(.smooth(duration: 1.1)) { arrived = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// A scene that melts into the window under it instead of ending on an edge.
    func airHorizonFade() -> some View {
        mask {
            LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The mark as a sheet of paper: warm white with a sage fold, the brand's own colours in both appearances.
private struct AirPaperPlane: View {
    var body: some View {
        Canvas { context, size in
            let points = BrandIconGeometry.mark.flatMap(\.points)
            let xs = points.map(\.x), ys = points.map(\.y)
            let bounds = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            let scale = min(size.width / bounds.width, size.height / bounds.height)
            for (index, polygon) in BrandIconGeometry.mark.enumerated() {
                var path = Path()
                path.addLines(polygon.points.map {
                    CGPoint(x: (size.width - bounds.width * scale) / 2 + ($0.x - bounds.minX) * scale,
                            y: (size.height - bounds.height * scale) / 2 + ($0.y - bounds.minY) * scale)
                })
                path.closeSubpath()
                let shade: [Color] = index == 0 ? [AirValley.color(0xFFFFFC), AirValley.color(0xE8E8DE)] : [AirValley.color(0x9AC7B4), AirValley.color(0x669982)]
                context.fill(path, with: .linearGradient(Gradient(colors: shade), startPoint: CGPoint(x: size.width, y: 0),
                                                         endPoint: CGPoint(x: size.width * 0.3, y: size.height)))
            }
        }
    }
}

/// The air the plane left behind: a curve that tapers to nothing at its tail.
private struct AirTrail: Shape {
    func path(in rect: CGRect) -> Path {
        let head = CGPoint(x: rect.maxX, y: rect.minY), tail = CGPoint(x: rect.minX, y: rect.maxY * 0.86)
        let bend = CGPoint(x: rect.minX + rect.width * 0.6, y: rect.maxY)
        var path = Path()
        path.move(to: tail)
        path.addQuadCurve(to: CGPoint(x: head.x, y: head.y - 0.8), control: CGPoint(x: bend.x, y: bend.y - 0.4))
        path.addLine(to: CGPoint(x: head.x, y: head.y + 0.8))
        path.addQuadCurve(to: tail, control: CGPoint(x: bend.x, y: bend.y + 0.4))
        path.closeSubpath()
        return path
    }
}

/// The sky, its sun or moon, and four ridges that pale into mist with distance, as hills do.
private struct AirValley: View {
    let mood: AirScene.Mood
    let detailed: Bool
    @Environment(\.colorScheme) private var scheme

    private struct Palette { let sky: [UInt32], light: UInt32, far: UInt32, near: UInt32, mist: UInt32 }

    private var palette: Palette {
        switch (mood, scheme == .dark) {
        case (.good, false): Palette(sky: [0x8FBFAE, 0xC6DFD2, 0xF0F3E4], light: 0xFFFBE6, far: 0xA9CBBC, near: 0x3F6B5A, mist: 0xE3EEE5)
        case (.good, true): Palette(sky: [0x0D1D1C, 0x1C3A34, 0x47796A], light: 0xDDF2E4, far: 0x366457, near: 0x0F211C, mist: 0x43705F)
        case (.calm, false): Palette(sky: [0xAFC0BF, 0xCFD9D6, 0xEBEEEA], light: 0xFFFFFF, far: 0xBAC9C4, near: 0x66827A, mist: 0xE3E8E5)
        case (.calm, true): Palette(sky: [0x141A1C, 0x222C2E, 0x46555A], light: 0xDCE6E8, far: 0x3A4A4C, near: 0x141D1D, mist: 0x46565A)
        case (.attention, false): Palette(sky: [0xA9BFB0, 0xEBD3A4, 0xFBEBCB], light: 0xFFF3D2, far: 0xC6C6A0, near: 0x4D6B56, mist: 0xF2E6C9)
        case (.attention, true): Palette(sky: [0x161C1E, 0x3B3526, 0x9A7138], light: 0xFFDFA6, far: 0x5F5637, near: 0x151D19, mist: 0x846538)
        case (.problem, false): Palette(sky: [0xA7B5B2, 0xE6BEAE, 0xF7DDD0], light: 0xFFEADF, far: 0xC7B5A8, near: 0x56685D, mist: 0xF0D9CD)
        case (.problem, true): Palette(sky: [0x171A1D, 0x412A2A, 0x94513F], light: 0xFFC9B5, far: 0x5E413B, near: 0x171B19, mist: 0x7C4A3E)
        }
    }

    var body: some View {
        let palette = self.palette, night = scheme == .dark
        Canvas { context, size in
            Self.sky(context, size, palette, night: night, stars: night && detailed)
            for layer in 0..<4 { ridge(context, size, palette, layer: layer) }
        }
    }

    private static func sky(_ context: GraphicsContext, _ size: CGSize, _ palette: Palette, night: Bool, stars: Bool) {
        let w = size.width, h = size.height, all = Path(CGRect(origin: .zero, size: size))
        context.fill(all, with: .linearGradient(Gradient(colors: palette.sky.map { color($0) }), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.74)))
        if stars {
            for index in 0..<26 {
                let x = noise(index, 1) * w, y = noise(index, 2) * h * 0.42, r = 0.5 + noise(index, 3) * 0.6
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.18 + 0.4 * noise(index, 4))))
            }
        }
        // The light: a wide glow low in the sky, and its disc.
        let sun = CGPoint(x: w * 0.77, y: h * 0.34), disc = min(h * 0.05, 13)
        context.fill(all, with: .radialGradient(Gradient(colors: [color(palette.light, night ? 0.30 : 0.85), color(palette.light, 0)]),
                                                center: sun, startRadius: 0, endRadius: h * (night ? 0.5 : 0.72)))
        context.fill(Path(ellipseIn: CGRect(x: sun.x - disc, y: sun.y - disc, width: disc * 2, height: disc * 2)), with: .color(color(palette.light, 0.94)))
    }

    /// One ridge, far (0) to near (3): it starts in its own tone and sinks into the mist of the one in front.
    private func ridge(_ context: GraphicsContext, _ size: CGSize, _ palette: Palette, layer: Int) {
        let w = size.width, h = size.height, depth = CGFloat(layer) / 3
        let base = h * (0.55 + 0.13 * CGFloat(layer)), rise = h * (0.115 - 0.02 * depth)
        func height(_ x: CGFloat) -> CGFloat {
            let t = x / max(h, 1) * (1.5 - 0.35 * depth) + CGFloat(layer) * 2.7
            let fine = layer < 2 ? 0.16 * sin(t * 7.3) : 0.05 * sin(t * 9)
            return base - rise * (0.55 * sin(t * 1.7) + 0.3 * sin(t * 3.1 + 1.3) + fine)
        }
        var path = Path()
        path.move(to: CGPoint(x: 0, y: h))
        for x in stride(from: CGFloat(0), through: w + 3, by: 3) { path.addLine(to: CGPoint(x: x, y: height(x))) }
        path.addLine(to: CGPoint(x: w + 3, y: h))
        path.closeSubpath()
        // Pines along the two near ridges, in clumps, give the hills a scale.
        if detailed, layer >= 2 {
            let tall = h * (layer == 2 ? 0.050 : 0.082), step: CGFloat = layer == 2 ? 5 : 8
            for index in 0..<Int(w / step) {
                let x = (CGFloat(index) + Self.noise(index, 10 + layer)) * step
                let clump = sin(x / h * 4.2 + CGFloat(layer) * 2) + 0.5 * sin(x / h * 9.7)
                guard clump > 0.25 else { continue }
                let tree = tall * (0.5 + 0.5 * Self.noise(index, 20 + layer)) * min(1, clump), half = tree * 0.2, foot = height(x) + tree * 0.15
                path.move(to: CGPoint(x: x, y: foot - tree))
                path.addLine(to: CGPoint(x: x + half, y: foot))
                path.addLine(to: CGPoint(x: x - half, y: foot))
                path.closeSubpath()
            }
        }
        let crest = Self.mix(palette.far, palette.near, Double(pow(depth, 1.15)))
        let foot = Self.mix(palette.mist, palette.near, Double(depth * depth) * 0.75)
        context.fill(path, with: .linearGradient(Gradient(colors: [crest, foot]), startPoint: CGPoint(x: 0, y: base - rise),
                                                 endPoint: CGPoint(x: 0, y: base + h * 0.24)))
    }

    static func color(_ rgb: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255, opacity: alpha)
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
        func part(_ shift: UInt32) -> Double { (Double((a >> shift) & 255) * (1 - t) + Double((b >> shift) & 255) * t) / 255 }
        return Color(.sRGB, red: part(16), green: part(8), blue: part(0))
    }

    /// A fixed place for each star and tree: the valley is the same every time.
    private static func noise(_ index: Int, _ salt: Int) -> CGFloat {
        var value = UInt64(truncatingIfNeeded: (index &* 73_856_093) ^ (salt &* 19_349_663)) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        value ^= value >> 29
        value = value &* 0xBF58_476D_1CE4_E5B9
        value ^= value >> 32
        return CGFloat(value & 0xFFFF) / 0xFFFF
    }
}
