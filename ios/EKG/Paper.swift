import SwiftUI

/** What lies on a piece of recording paper. Indices count samples; the grid is fixed to index 0. */
struct PaperContent {
    var values: [Int16] = []
    var origin = 0 // index of values[0]
    var markers: [PaperMarker] = []
    var spots: [PaperSpot] = []
    var gaps: [Range<Int>] = []
    var poor: [Range<Int>] = [] // disturbed signal, not searched
    var scale = PaperScale()
    var gapName = "Lücke"
    /// Printed along the paper: this is not anybody's ECG.
    var stamp: String?
}

/** A stretch the app marked; [number] as in the list of places. */
struct PaperSpot {
    var range: Range<Int>
    var number: Int
}

/**
 * Draws trace, grid, markers and gaps on paper. [from] is the index at the left edge, [slots] the visible width in
 * values. [small]: the preview in the list, without numbers and texts.
 */
struct PaperView: View {
    let content: PaperContent
    let from: Double
    let slots: Double
    var small = false

    /// 1 mV is 1/2.1 of the paper; paper taller than in the design gets more room above, not a larger trace.
    static func pointsPerMillivolt(_ scale: PaperScale, height: Double) -> Double { min(height, 242) / 2.1 * scale.zoom }

    static func baseLine(_ scale: PaperScale, height: Double, small: Bool) -> Double {
        height * (scale.inverted ? 0.28 : small ? 0.7 : 0.72)
    }

    static func y(_ value: Int16, scale: PaperScale, height: Double, small: Bool) -> Double {
        baseLine(scale, height: height, small: small)
            - Double(Int(value) - scale.baseline) / 1000 * pointsPerMillivolt(scale, height: height)
    }

    var body: some View {
        Canvas { ctx, size in
            let perValue = size.width / slots
            func x(_ index: Double) -> Double { (index - from) * perValue }
            grid(ctx, size, x)
            stamps(ctx, size, x)
            for spot in content.spots { tint(spot, ctx, size, x) }
            trace(ctx, size, x)
            for part in content.poor { disturbed(part, ctx, size, x) }
            for gap in content.gaps { draw(gap, ctx, size, x) }
            for spot in content.spots { label(spot, ctx, size, x) }
            for marker in content.markers { draw(marker, ctx, size, x) }
        }
        .background(Palette.paper)
        .clipped()
    }

    /// 0.2 s and 0.1 mV fine, 1 s and 0.5 mV strong.
    private func grid(_ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        let base = Self.baseLine(content.scale, height: size.height, small: small)
        let millivolt = Self.pointsPerMillivolt(content.scale, height: size.height)
        for (seconds, step, color, width) in [(0.2, 0.1, Palette.gridMinor, 0.8), (1, 0.5, Palette.gridMajor, 1)] {
            var lines = Path()
            let values = seconds * LivePaper.rate
            for i in Int((from / values).rounded(.up))...max(Int((from / values).rounded(.up)), Int((from + slots) / values)) {
                lines.move(to: CGPoint(x: x(Double(i) * values), y: 0))
                lines.addLine(to: CGPoint(x: x(Double(i) * values), y: size.height))
            }
            let gap = step * millivolt
            if gap > 2.4 { // finer would only be a grey area
                for k in Int((base - size.height) / gap)...Int(base / gap) {
                    lines.move(to: CGPoint(x: 0, y: base - Double(k) * gap))
                    lines.addLine(to: CGPoint(x: size.width, y: base - Double(k) * gap))
                }
            }
            ctx.stroke(lines, with: .color(color), lineWidth: width)
        }
    }

    private func trace(_ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        var path = Path()
        var down = false
        let first = max(0, Int(from) - content.origin - 1)
        let last = min(content.values.count, Int(from + slots) - content.origin + 2)
        guard first < last else { return }
        for i in first..<last {
            let value = content.values[i]
            guard value != missingValue, Double(content.origin + i) <= from + slots else { down = false; continue }
            let p = CGPoint(x: x(Double(content.origin + i)), y: Self.y(value, scale: content.scale, height: size.height, small: small))
            if down { path.addLine(to: p) } else { path.move(to: p) }
            down = true
        }
        ctx.stroke(path, with: .color(Palette.ink), style: StrokeStyle(lineWidth: small ? 1.3 : 1.7, lineJoin: .round))
    }

    /// Measured, but too disturbed to be searched: a hatched band under the trace, with words.
    private func disturbed(_ part: Range<Int>, _ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        let left = max(x(Double(part.lowerBound)), -4), right = min(x(Double(part.upperBound)), size.width + 4)
        guard right - left > 1, !small else { return }
        let band = CGRect(x: left, y: size.height - 12, width: right - left, height: 12)
        Hatching.draw(ctx, band, Palette.paperMuted)
        let text = ctx.resolve(Text("Signal gestört").font(.custom("B612-Bold", fixedSize: 12)).foregroundColor(Palette.ink))
        let box = text.measure(in: size)
        let visible = min(right, size.width - 14)
        guard box.width + 12 < visible - max(left, 0) else { return }
        let middle = (max(left, 0) + visible) / 2
        ctx.fill(Path(CGRect(x: middle - box.width / 2 - 4, y: size.height - 32, width: box.width + 8, height: 18)), with: .color(Palette.paper))
        ctx.draw(text, at: CGPoint(x: middle, y: size.height - 23))
    }

    /// Nothing was measured here: blank paper in a dashed frame.
    private func draw(_ gap: Range<Int>, _ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        let left = max(x(Double(gap.lowerBound)), -4), right = min(x(Double(gap.upperBound)), size.width + 4)
        guard right - left > 1 else { return }
        let box = Path(CGRect(x: left, y: -2, width: right - left, height: size.height + 4))
        ctx.fill(box, with: .color(Palette.paper))
        ctx.stroke(box, with: .color(Palette.paperMuted), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        guard !small else { return }
        let seconds = Int(Double(gap.count) / LivePaper.rate)
        let text = ctx.resolve(Text("\(content.gapName) \(seconds / 60):\(String(format: "%02d", seconds % 60))")
            .font(.custom("B612-Regular", fixedSize: 12)).foregroundColor(Palette.paperMuted))
        let visible = min(right, size.width - 14) // the teeth cover the rest
        if text.measure(in: size).width + 12 < visible - left {
            ctx.draw(text, at: CGPoint(x: (left + visible) / 2, y: size.height / 2))
        }
    }

    /// By hand with a blue pen: a slightly bent line, on large paper with the number in a circle.
    private func draw(_ marker: PaperMarker, _ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        let at = x(Double(marker.index))
        guard at > -20, at < size.width + 20 else { return }
        var line = Path()
        line.move(to: CGPoint(x: at, y: small ? 3 : 26))
        line.addQuadCurve(to: CGPoint(x: at - 0.5, y: size.height - 6), control: CGPoint(x: at + 1.5, y: size.height / 2))
        ctx.stroke(line, with: .color(Palette.pen), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        guard !small else { return }
        let ring = Path(ellipseIn: CGRect(x: -11, y: -10, width: 22, height: 20))
            .applying(CGAffineTransform(rotationAngle: -0.2).concatenating(CGAffineTransform(translationX: at, y: 15)))
        ctx.stroke(ring, with: .color(Palette.pen), lineWidth: 2)
        ctx.draw(Text("\(marker.number)").font(.custom("B612-Bold", fixedSize: 12)).foregroundColor(Palette.pen), at: CGPoint(x: at, y: 15))
    }

    private func tint(_ spot: PaperSpot, _ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        let left = max(x(Double(spot.range.lowerBound)), -4), right = min(x(Double(spot.range.upperBound)), size.width + 4)
        guard right > left else { return }
        ctx.fill(Path(CGRect(x: left, y: 0, width: right - left, height: size.height)), with: .color(Palette.spot.opacity(0.18)))
        var line = Path()
        line.move(to: CGPoint(x: left, y: size.height - 3))
        line.addLine(to: CGPoint(x: right, y: size.height - 3))
        ctx.stroke(line, with: .color(Palette.spot), lineWidth: 3)
    }

    /// Lower than a marker's ring, so that both can be read; it stays in view while a long stretch passes.
    private func label(_ spot: PaperSpot, _ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        let left = x(Double(spot.range.lowerBound)), right = x(Double(spot.range.upperBound))
        guard right > 0, left < size.width else { return }
        let at = min(max(left + 11, 14), max(right - 11, 14))
        let ring = Path(ellipseIn: CGRect(x: at - 11, y: 30, width: 22, height: 20))
        ctx.fill(ring, with: .color(Palette.paper))
        ctx.stroke(ring, with: .color(Palette.spot), lineWidth: 2)
        ctx.draw(Text("\(spot.number)").font(.custom("B612-Bold", fixedSize: 12)).foregroundColor(Palette.spot), at: CGPoint(x: at, y: 40))
    }

    /// Below the trace, every 4 s, so that at least one is always in view.
    private func stamps(_ ctx: GraphicsContext, _ size: CGSize, _ x: (Double) -> Double) {
        guard let stamp = content.stamp, !small else { return }
        let text = ctx.resolve(Text(stamp).font(.custom("B612-Bold", fixedSize: 11)).tracking(1).foregroundColor(Palette.error))
        let box = text.measure(in: size)
        let every = 4 * LivePaper.rate
        for k in Int((from / every).rounded(.down)) - 1...Int((from + slots) / every) {
            var c = ctx
            c.translateBy(x: x((Double(k) + 0.35) * every), y: size.height - 18)
            c.rotate(by: .degrees(-4))
            let frame = CGRect(x: -box.width / 2 - 7, y: -box.height / 2 - 4, width: box.width + 14, height: box.height + 8)
            c.stroke(Path(roundedRect: frame, cornerRadius: 3), with: .color(Palette.error), lineWidth: 1.5)
            c.draw(text, at: .zero)
        }
    }
}

/** Slanted lines: disturbed signal, told from a gap without colour. Used by the curve and the pulse chart. */
enum Hatching {
    static func draw(_ ctx: GraphicsContext, _ area: CGRect, _ color: Color) {
        var c = ctx
        c.clip(to: Path(area))
        var lines = Path()
        for x in stride(from: area.minX - area.height, through: area.maxX, by: 6) {
            lines.move(to: CGPoint(x: x, y: area.maxY))
            lines.addLine(to: CGPoint(x: x + area.height, y: area.minY))
        }
        c.stroke(lines, with: .color(color), lineWidth: 1)
    }
}

// MARK: Edges

/** Paper torn off on the right. */
struct TornShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: .zero)
            for i in 0...18 { p.addLine(to: CGPoint(x: r.width - (i % 2 == 0 ? 7 : 0), y: r.height * CGFloat(i) / 18)) }
            p.addLine(to: CGPoint(x: 0, y: r.height))
            p.closeSubpath()
        }
    }
}

/** Teeth of the recorder head that tear the paper. */
struct TeethShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.width, y: 0))
            for i in 0...22 { p.addLine(to: CGPoint(x: i % 2 == 0 ? r.width : 0, y: r.height * CGFloat(i) / 22)) }
            p.addLine(to: CGPoint(x: r.width, y: r.height))
            p.closeSubpath()
        }
    }
}

private struct PenShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: r.midY))
            p.addLine(to: CGPoint(x: 11, y: 0))
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: 0), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: 7)
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: 11, y: r.maxY), radius: 7)
            p.addLine(to: CGPoint(x: 11, y: r.maxY))
            p.closeSubpath()
        }
    }
}

// MARK: Recorder

/** The recorder: paper runs to the left out of the head, the pen follows the signal. After STOPP the strip is torn off. */
struct RecorderBay: View {
    let paper: LivePaper
    let stamp: String?
    let writing: Bool
    let torn: Bool
    @Environment(\.accessibilityReduceMotion) private var calm

    private static let window = 5.4 * LivePaper.rate

    var body: some View {
        // 30 pictures a second are smooth at this speed; torn paper stands still, "reduce motion" moves with the packets
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: torn || calm)) { timeline in
            let right = torn ? Double(paper.end) : paper.position(at: timeline.date.timeIntervalSince1970)
            GeometryReader { geo in
                let paperWidth = geo.size.width - 34, height = geo.size.height - 18
                ZStack(alignment: .topLeading) {
                    strip(right).frame(width: paperWidth, height: height).offset(y: 9)
                    head(geo.size.height).offset(x: geo.size.width - 40)
                    if !torn {
                        pen.offset(x: geo.size.width - 50, y: 9 + penHeight(right, paperWidth, height) - 8)
                    }
                }
            }
        }
        .background(Well(shape: Rectangle()))
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("EKG-Kurve, letzte 5 Sekunden")
        .accessibilityValue("\(paper.values.filter { $0 != missingValue }.count) Werte")
        .accessibilityIdentifier("liveTrace")
    }

    private func strip(_ right: Double) -> some View {
        var content = PaperContent(values: paper.values, origin: paper.origin, markers: paper.markers, gaps: paper.gaps,
                                   scale: paper.scale, gapName: "kein Signal", stamp: stamp)
        if paper.silent, Int(right) > paper.end { content.gaps.append(paper.end..<Int(right)) }
        return PaperView(content: content, from: right - Self.window, slots: Self.window)
            .overlay(LinearGradient(colors: [.black.opacity(0.2), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.07, y: 0.5)))
            .clipShape(torn ? AnyShape(TornShape()) : AnyShape(Rectangle()))
            .rotationEffect(.degrees(torn ? -1.1 : 0))
            .offset(x: torn ? -14 : 0)
            .animation(calm ? nil : .timingCurve(0.3, 1.4, 0.5, 1, duration: 0.45), value: torn)
    }

    private func head(_ height: CGFloat) -> some View {
        LinearGradient(colors: [Palette.headLeft, Palette.headRight], startPoint: .leading, endPoint: .trailing)
            .overlay(alignment: .leading) {
                HStack(spacing: 0) { Color.black.frame(width: 1); Color.white.opacity(0.2).frame(width: 1) }
            }
            .frame(width: 40, height: height)
            .background(alignment: .leading) {
                TeethShape().fill(Palette.headLeft).frame(width: 7, height: height).offset(x: -7)
            }
    }

    private var pen: some View {
        PenShape().fill(LinearGradient(colors: writing ? [Palette.orangeTop, Palette.orangeBottom] : [Palette.penIdleTop, Palette.penIdleBottom],
                                       startPoint: .top, endPoint: .bottom))
            .frame(width: 44, height: 16)
    }

    /// Where the trace is at the tip of the pen; without a signal the pen rests on the base line.
    private func penHeight(_ right: Double, _ width: Double, _ height: Double) -> Double {
        let tip = Int(right - Self.window * 16 / width) - paper.origin
        let rest = PaperView.baseLine(paper.scale, height: height, small: false)
        guard paper.values.indices.contains(tip), paper.values[tip] != missingValue else { return rest }
        return min(max(PaperView.y(paper.values[tip], scale: paper.scale, height: height, small: false), 8), height - 8)
    }
}

// MARK: Strips

/** A torn-off strip in the tray. */
struct PaperStrip<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Palette.ink)
            .background(Palette.paper)
            .clipShape(TornShape())
            .padding(.trailing, 20)
    }
}

/** A strip with a headline and text, no trace. */
struct TextStrip<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        PaperStrip {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.paper(16, bold: true, relativeTo: .callout))
                content.font(.subheadline)
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 24))
        }
    }
}

/** Strips that can be opened slide a little when touched. */
struct StripButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var calm

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(x: configuration.isPressed ? 5 : 0)
            .animation(calm ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/** Small stamp next to a date. */
struct StampLabel: View {
    let text: String

    var body: some View {
        Text(text).font(.paper(10, bold: true, relativeTo: .caption2)).tracking(0.6).foregroundStyle(Palette.error)
            .lineLimit(1)
            .padding(EdgeInsets(top: 2, leading: 5, bottom: 2, trailing: 5))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.error, lineWidth: 1.5))
            .rotationEffect(.degrees(-3))
    }
}
