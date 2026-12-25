import EkgCore
import SwiftUI

/** What the screen shows about a whole recording, prepared once: a long one has hundreds of thousands of values. */
struct Review {
    let input: ReportInput
    let places: [Place]
    let pulse: [(range: Range<Int>, bpm: Double?)]
    /** Share that was not searched because the signal was disturbed, in percent, rounded up. */
    let disturbed: Int

    init(_ input: ReportInput) {
        self.input = input
        let gaps = input.gaps
        places = input.places
        pulse = input.pulse(gaps: gaps)
        let poor = input.poor.reduce(0) { sum, p in sum + p.count - gaps.reduce(0) { $0 + $1.clamped(to: p).count } }
        disturbed = input.values.isEmpty ? 0 : (poor * 100 + input.values.count - 1) / input.values.count
    }

    func time(_ index: Int) -> String { Format.shared.short(sec: Double(index / max(1, input.rate))) }
}

/** "Stellen zum Nachschauen": the pulse over the whole recording and the places; a tap shows one on the paper. */
struct PlacesStrip: View {
    let review: Review?
    /** Still recording: only the own markers, the app searches when it is over. */
    let running: Bool
    let jump: (Place) -> Void

    var body: some View {
        TextStrip(title: "Stellen zum Nachschauen") {
            if let review {
                content(review)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Die App sucht Stellen …")
                }
            }
        }
    }

    @ViewBuilder private func content(_ review: Review) -> some View {
        let places = running ? review.places.filter { $0.marker != nil } : review.places
        PulseChart(review: review, places: places)
        if !running && review.disturbed > 0 {
            Text("\(review.disturbed) % nicht durchsucht (Signal gestört)").font(.footnote).foregroundStyle(Palette.paperMuted)
        }
        status(review, places).font(.footnote).foregroundStyle(Palette.paperMuted)
            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("placesStatus")
        LazyVStack(spacing: 0) {
            ForEach(places.indices, id: \.self) { i in row(review, places, i) }
        }
    }

    private func status(_ review: Review, _ places: [Place]) -> Text {
        if running { return Text("Die App sucht Stellen, sobald die Aufzeichnung beendet ist.") }
        if !review.input.searched { return Text("Nicht durchsucht: Die Aufzeichnung ist zu kurz oder das Signal zu unruhig.") }
        if review.input.spots.isEmpty {
            return Text("\(places.isEmpty ? "Keine Stellen markiert." : "Von der App keine Stellen markiert.") Das heißt nicht, dass es nichts zu sehen gibt: Die App kann Stellen übersehen.")
        }
        return Text("Die App markiert nur, was in der Kurve auffällt. Sie kann Stellen übersehen oder falsch markieren.")
    }

    private func row(_ review: Review, _ places: [Place], _ i: Int) -> some View {
        let place = places[i], time = review.time(place.range.lowerBound), own = place.marker != nil
        return Button { jump(place) } label: {
            HStack(spacing: 10) {
                MarkerRing(number: place.number, color: own ? Palette.pen : Palette.spot)
                VStack(alignment: .leading, spacing: 1) {
                    Text(place.title).font(.subheadline.bold())
                    Text(own ? time : "\(time) · von der App").font(.footnote).foregroundStyle(Palette.paperMuted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Palette.paperMuted)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Palette.line.frame(height: 1) }
        .accessibilityLabel(place.marker.map { "Marker \($0) bei \(time)" } ?? "Stelle \(place.number): \(place.title) bei \(time), von der App")
        .accessibilityIdentifier(place.marker.map { "marker\($0)" } ?? "spot\(places[...i].filter { $0.spot != nil }.count)")
    }
}

/** Pulse over the whole recording, one value per 10 s, with the numbers of the places above. */
private struct PulseChart: View {
    let review: Review
    let places: [Place]

    var body: some View {
        let known = review.pulse.compactMap(\.bpm)
        if let low = known.min(), let high = known.max() {
            VStack(alignment: .leading, spacing: 2) {
                Text("Puls \(Int(low.rounded()) == Int(high.rounded()) ? "\(Int(low.rounded()))" : "\(Int(low.rounded()))–\(Int(high.rounded()))") Schläge je Minute").font(.footnote)
                Canvas { ctx, size in draw(ctx, size, low: low - 5, high: high + 5) }
                    .frame(height: 90)
                Ends {
                    Text(review.time(0))
                } trailing: {
                    Text(review.time(review.input.values.count))
                }
                .font(.caption2).foregroundStyle(Palette.paperMuted)
                if let legend { Text(legend).font(.caption2).foregroundStyle(Palette.paperMuted) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pulsverlauf, \(Int(low.rounded())) bis \(Int(high.rounded())) Schläge je Minute. \(legend ?? "")")
            .accessibilityIdentifier("pulseChart")
        } else {
            Text("Kein Pulsverlauf: zu wenig brauchbares Signal.").font(.footnote).foregroundStyle(Palette.paperMuted)
        }
    }

    /// What breaks the line, only as far as it occurs.
    private var legend: String? {
        let parts = [review.input.gaps.isEmpty ? nil : "Grau: Lücke", review.input.poor.isEmpty ? nil : "Schraffiert: Signal gestört"]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, low: Double, high: Double) {
        let total = Double(max(1, review.input.values.count))
        func x(_ index: Int) -> CGFloat { 10 + (size.width - 20) * CGFloat(Double(index) / total) }
        func y(_ bpm: Double) -> CGFloat { size.height - (size.height - 28) * CGFloat((bpm - low) / (high - low)) - 2 }

        func area(_ r: Range<Int>) -> CGRect {
            CGRect(x: x(r.lowerBound), y: 20, width: max(1.5, x(r.upperBound) - x(r.lowerBound)), height: size.height - 20)
        }
        for r in review.input.gaps { ctx.fill(Path(area(r)), with: .color(Palette.paperMuted.opacity(0.3))) }
        for r in review.input.poor { Hatching.draw(ctx, area(r), Palette.paperMuted) }

        var taken = -CGFloat.infinity // numbers that would cover each other are left out; the line stays
        for place in places {
            let at = x(place.range.lowerBound), color = place.marker != nil ? Palette.pen : Palette.spot
            ctx.fill(Path(CGRect(x: at - 1.5, y: 20, width: 3, height: size.height - 20)), with: .color(color.opacity(0.45)))
            guard at - taken >= 21 else { continue }
            taken = at
            ctx.stroke(Path(ellipseIn: CGRect(x: at - 9, y: 1, width: 18, height: 18)), with: .color(color), lineWidth: 2)
            ctx.draw(Text("\(place.number)").font(.custom("B612-Bold", fixedSize: 10)).foregroundColor(color), at: CGPoint(x: at, y: 10))
        }
        var line = Path()
        var drawing = false
        for bucket in review.pulse {
            guard let bpm = bucket.bpm else { drawing = false; continue }
            let from = CGPoint(x: x(bucket.range.lowerBound), y: y(bpm)), to = CGPoint(x: x(bucket.range.upperBound), y: y(bpm))
            if drawing { line.addLine(to: from) } else { line.move(to: from) }
            line.addLine(to: to)
            drawing = true
        }
        ctx.stroke(line, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
    }
}
