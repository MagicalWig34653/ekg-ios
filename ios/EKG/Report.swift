import UIKit

/**
 * The PDF report of one recording: overview with the pulse over time, then 30 s of the trace around every place: the
 * markers set by the user and what the app marked as worth a look. Nothing is judged. A4 landscape, strips in true size
 * (25 mm/s, 10 mm/mV), unfiltered. Kept free of the core, so that it can be checked without the app.
 */
/** A place the app marked by itself. The names say only what can be seen in the curve. */
struct Spot: Equatable {
    enum Kind: CaseIterable { case earlyBeat, longPause, irregular, pulseJump }
    var kind: Kind
    var range: Range<Int> // sample indices
    var count = 1
}

extension Spot.Kind {
    var title: String {
        switch self {
        case .earlyBeat: "Schlag früher als erwartet"
        case .longPause: "Lange Pause"
        case .irregular: "Takt unregelmäßig"
        case .pulseJump: "Plötzlicher Pulssprung"
        }
    }

    /** What had to be seen in the curve. */
    var rule: String {
        switch self {
        case .earlyBeat: "Abstand zum Schlag davor mehr als 20 % kürzer als der Schnitt der Schläge davor."
        case .longPause: "Zwischen zwei Schlägen mehr als 2 Sekunden kein Schlag zu erkennen."
        case .irregular: "Mindestens 30 Sekunden lang stark schwankende Abstände zwischen den Schlägen."
        case .pulseJump: "Puls innerhalb weniger Sekunden um mehr als 30 Schläge je Minute verändert."
        }
    }
}

/** A marker or a spot; both are numbered together, by time, in the app and in the report. */
struct Place: Identifiable {
    var number: Int
    var range: Range<Int>
    var marker: Int? // the user's marker number
    var spot: Spot?
    var id: Int { number }
    var title: String {
        guard let spot else { return "Dein Marker \(marker ?? 0)" }
        return spot.count > 1 ? "\(spot.kind.title) (\(spot.count)×)" : spot.kind.title
    }
}

struct ReportInput {
    static let missing = Int16.min
    var start: Date
    var strap: String?
    var rate: Int
    /// The whole recording; where nothing was received, [missing].
    var values: [Int16]
    var markers: [Int] // sample indices
    var poor: [Range<Int>] // poor signal, by the contact rule of the core
    var spots: [Spot] = []
    /** False: too short or too unquiet to be searched at all. */
    var searched = true

    var places: [Place] {
        // a marker set while nothing arrived sits right behind the last value
        let own = markers.map { min($0, max(0, values.count - 1)) }.sorted().enumerated()
            .map { Place(number: 0, range: $1..<$1 + 1, marker: $0 + 1) }
        return (own + spots.map { Place(number: 0, range: $0.range, spot: $0) })
            .sorted { ($0.range.lowerBound, $0.marker == nil ? 1 : 0) < ($1.range.lowerBound, $1.marker == nil ? 1 : 0) }
            .enumerated().map { var p = $1; p.number = $0 + 1; return p }
    }

    var gaps: [Range<Int>] {
        var gaps: [Range<Int>] = []
        var from: Int?
        for (i, v) in values.enumerated() {
            if v == ReportInput.missing { from = from ?? i } else if let f = from { gaps.append(f..<i); from = nil }
        }
        if let from { gaps.append(from..<values.count) }
        return gaps
    }

    /** One value per 10 s; none where the signal is missing or poor. */
    func pulse(gaps: [Range<Int>]) -> [(range: Range<Int>, bpm: Double?)] {
        let step = 10 * rate
        return stride(from: 0, to: values.count, by: step).map { at in
            let range = at..<min(at + step, values.count)
            let usable = range.count >= step / 2 && !gaps.contains { $0.overlaps(range) } && !poor.contains { $0.overlaps(range) }
            return (range, usable ? ReportInput.beatsPerMinute(values[range], rate: rate) : nil)
        }
    }

    /** From the median distance between the peaks (over 60 % of the deflection, at least 0.3 s apart). */
    static func beatsPerMinute(_ values: ArraySlice<Int16>, rate: Int) -> Double? {
        let sorted = values.sorted()
        guard let low = sorted.first, let high = sorted.last else { return nil }
        let base = Int(sorted[sorted.count / 2])
        let up = Int(high) - base, down = base - Int(low)
        let sign = down > up ? -1 : 1 // strap worn upside down
        let peak = max(up, down)
        guard peak >= 200 else { return nil }
        var peaks: [Int] = []
        for i in values.indices where Double(sign * (Int(values[i]) - base)) > 0.6 * Double(peak) {
            if peaks.last.map({ Double(i - $0) > 0.3 * Double(rate) }) ?? true { peaks.append(i) }
        }
        guard peaks.count >= 4 else { return nil }
        let distances = zip(peaks.dropFirst(), peaks).map { $0 - $1 }.sorted()
        return 60 * Double(rate) / Double(distances[distances.count / 2])
    }
}

func reportPDF(_ input: ReportInput) -> Data { Report(input).data() }

private let mm: CGFloat = 72 / 25.4
private let page = CGRect(x: 0, y: 0, width: 297 * mm, height: 210 * mm)
private let margin: CGFloat = 14 // mm, as are all positions below
private let rightEdge: CGFloat = 283

private let ink = UIColor(white: 0.08, alpha: 1)
private let muted = UIColor(white: 0.35, alpha: 1)
private let rule = UIColor(white: 0.65, alpha: 1)
private let markerBlue = UIColor(red: 0.07, green: 0.33, blue: 0.72, alpha: 1)
private let spotBrown = UIColor(red: 0.54, green: 0.32, blue: 0.00, alpha: 1)
private let gridMinor = UIColor(red: 0.96, green: 0.85, blue: 0.83, alpha: 1)
private let gridMajor = UIColor(red: 0.87, green: 0.62, blue: 0.59, alpha: 1)
private let gapFill = UIColor(white: 0.86, alpha: 1)
private let poorLine = UIColor(red: 0.66, green: 0.40, blue: 0.02, alpha: 1)

private struct Report {
    private let input: ReportInput
    private let total: Int
    private let places: [Place]
    private let gaps: [Range<Int>]
    private let pulse: [(range: Range<Int>, bpm: Double?)]
    /** Start of each strip page and the places it was made for, in the order of the pages. */
    private let sheets: [(from: Int, place: Place)]

    private let firstPageRows = 7
    private let nextPageRows = 21
    private static let spotSheets = 40

    init(_ input: ReportInput) {
        self.input = input
        total = input.values.count
        places = input.places
        gaps = input.gaps
        pulse = input.pulse(gaps: input.gaps)
        sheets = Report.sheets(places, total: input.values.count, rate: input.rate)
    }

    /** 30 s around the middle of the place; a longer one starts 5 s before it. */
    private static func window(_ place: Place, total: Int, rate: Int) -> Int {
        let length = min(30 * rate, total)
        let wanted = place.range.count <= length
            ? (place.range.lowerBound + place.range.upperBound) / 2 - length / 2
            : place.range.lowerBound - 5 * rate
        return max(0, min(wanted, total - length))
    }

    /**
     * Every marker has its own page. A spot gets one unless it is to be seen on an earlier page already, and at most
     * [spotSheets] of them do, so that a restless recording does not become a book.
     */
    private static func sheets(_ places: [Place], total: Int, rate: Int) -> [(from: Int, place: Place)] {
        let length = min(30 * rate, total)
        var shown = places.filter { $0.marker != nil }.map { window($0, total: total, rate: rate) }
        var ofSpots = 0
        return places.compactMap { place in
            let from = window(place, total: total, rate: rate)
            guard place.marker == nil else { return (from, place) }
            let end = min(place.range.upperBound, place.range.lowerBound + 20 * rate)
            guard ofSpots < spotSheets, !shown.contains(where: { $0 <= place.range.lowerBound && end <= $0 + length }) else { return nil }
            shown.append(from)
            ofSpots += 1
            return (from, place)
        }
    }

    /** The page on which a place is to be seen. */
    private func sheetPage(_ place: Place) -> Int? {
        let length = min(30 * input.rate, total)
        let index = sheets.firstIndex { $0.place.number == place.number }
            ?? sheets.firstIndex { $0.from <= place.range.lowerBound && place.range.lowerBound < $0.from + length }
        return index.map { overviewPages + $0 + 1 }
    }

    // MARK: Pages

    private var overviewPages: Int { 1 + max(0, places.count - firstPageRows + nextPageRows - 1) / nextPageRows }
    private var pageCount: Int { overviewPages + sheets.count }

    func data() -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "EKG-Bericht \(date(input.start))", kCGPDFContextCreator as String: "EKG"]
        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { pdf in
            var number = 0
            func newPage(_ title: String) {
                pdf.beginPage()
                number += 1
                header(title)
                footer(number)
            }
            newPage("EKG-Aufzeichnung · Übersicht")
            overview(pdf.cgContext)
            for first in stride(from: firstPageRows, to: places.count, by: nextPageRows) {
                newPage("EKG-Aufzeichnung · Übersicht (Fortsetzung)")
                table(pdf.cgContext, rows: first..<min(first + nextPageRows, places.count), top: 34)
            }
            for sheet in sheets {
                let place = sheet.place, at = place.range.lowerBound
                let name = place.marker == nil ? place.spot!.kind.title : place.title
                newPage("Stelle \(place.number) · \(name) bei \(time(at)) · \(clock(at))")
                strips(pdf.cgContext, sheet.place, from: sheet.from)
            }
        }
    }

    private var isExample: Bool { input.strap?.hasPrefix("Beispieldaten") == true }

    private func header(_ title: String) {
        text(title, margin, 11, 15, bold: true)
        let source = isExample ? "BEISPIELDATEN, kein EKG eines Menschen" : input.strap ?? "Gurt unbekannt"
        text("Aufgezeichnet \(date(input.start)) · \(source) · 1 Ableitung · \(input.rate) Werte je Sekunde", margin, 19, 8.5)
        text("Name: ______________________   geb.: ____________", rightEdge, 19, 8.5, align: .right)
        line(margin, 25, rightEdge, 25, ink, 1)
    }

    private func footer(_ number: Int) {
        line(margin, 193, rightEdge, 193, rule, 0.5)
        let example = isExample ? "BEISPIELDATEN · " : ""
        text("\(example)Kein Medizinprodukt. Keine Diagnose, kein Ersatz für ärztliche Untersuchung. Bei Beschwerden zum Arzt, im Notfall 112.",
             margin, 195, 8, color: muted)
        text("Seite \(number) von \(pageCount)", rightEdge, 195, 8, color: muted, align: .right)
    }

    // MARK: Overview

    private func overview(_ g: CGContext) {
        let known = pulse.compactMap(\.bpm)
        let mean = known.isEmpty ? "–" : "\(Int((known.reduce(0, +) / Double(known.count)).rounded()))"
        let span = known.isEmpty ? "–" : "\(Int(known.min()!.rounded())) / \(Int(known.max()!.rounded()))"
        let lost = gaps.reduce(0) { $0 + $1.count }
        let poorSeconds = input.poor.reduce(0) { sum, p in
            sum + p.count - gaps.reduce(0) { $0 + $1.clamped(to: p).count }
        }
        // rounded down: 99.6 % is not all of it
        let usable = total == 0 ? 0 : (total - lost - poorSeconds) * 100 / total
        let tiles = [("Dauer", time(total)), ("Puls Mittel", mean), ("Puls min / max", span), ("Brauchbares Signal", total < 10 * input.rate ? "nicht geprüft" : "\(usable) %"),
                     ("Lücken", lost == 0 ? "keine" : time(lost)), ("Schlechtes Signal", poorSeconds == 0 ? "keins" : time(poorSeconds)),
                     ("Deine Marker", "\(input.markers.count)"), ("Von der App", input.searched ? "\(input.spots.count)" : "–")]
        let width = (rightEdge - margin - 7 * 3) / 8
        for (i, tile) in tiles.enumerated() {
            let x = margin + CGFloat(i) * (width + 3)
            let box = UIBezierPath(roundedRect: rect(x, 29, width, 16), cornerRadius: 4)
            rule.setStroke()
            box.lineWidth = 0.7
            box.stroke()
            text(tile.0, x + 2.5, 31, 7.5, color: muted)
            text(tile.1, x + 2.5, 36, 14, bold: true)
        }

        text("Puls über die Aufzeichnung (Schläge je Minute)", margin, 50, 10.5, bold: true)
        chart(g)

        let nothing = !input.searched
            ? "Die App hat nicht nach Stellen gesucht: Die Aufzeichnung ist zu kurz oder das Signal zu unruhig."
            : "Keine Stellen markiert. Das heißt nicht, dass es nichts zu sehen gibt: Die App kann Stellen übersehen."
        if places.isEmpty {
            text("Du hast keine Marker gesetzt. Deshalb enthält dieser Bericht keine Kurvenstreifen.", margin, 120, 11, bold: true)
            text(nothing, margin, 127, 10)
            text("Die vollständige Kurve steht in der exportierten EDF+-Datei.", margin, 133, 10)
        } else {
            text("Stellen zum Nachschauen", margin, 109.5, 10.5, bold: true)
            table(g, rows: 0..<min(firstPageRows, places.count), top: 114)
        }

        if !places.isEmpty, input.spots.isEmpty { text(nothing.replacingOccurrences(of: "Keine Stellen", with: "Von der App keine Stellen"), margin, 169.5, 8.5) }
        let omitted = places.filter { sheetPage($0) == nil }.count
        if omitted > 0 {
            text("Kurvenstreifen gibt es für deine Marker und für nur die ersten \(Report.spotSheets) Stellen der App; die ganze Kurve steht in der EDF+-Datei.",
                 margin, 169.5, 8.5)
        }
        text("Blau: deine Marker. Braun: von der App an sichtbaren Merkmalen der Kurve markiert, keine Bewertung. Puls je 10 s aus brauchbarem Signal.",
             margin, 174, 8.5)
        text("Die App kann Stellen übersehen oder falsch markieren, erst recht bei Bewegung. Grau = Lücke. Schraffiert = Signal gestört, dort wird nicht gesucht.",
             margin, 178.5, 8.5)
        if !gaps.isEmpty { text("Lücken: " + list(gaps), margin, 183, 8.5) }
        if !input.poor.isEmpty { text("Schlechtes Signal: " + list(input.poor), margin, 187.5, 8.5) }
    }

    private func list(_ ranges: [Range<Int>]) -> String {
        let shown = ranges.prefix(6).map { "\(time($0.lowerBound)) – \(time($0.upperBound))" }.joined(separator: ", ")
        return ranges.count > 6 ? "\(shown) und \(ranges.count - 6) weitere (im Pulsverlauf zu sehen)" : shown
    }

    private func chart(_ g: CGContext) {
        let left = margin + 10, right = rightEdge - 4, top: CGFloat = 65, bottom: CGFloat = 102
        let known = pulse.compactMap(\.bpm)
        let low = (((known.min() ?? 60) - 5) / 20).rounded(.down) * 20
        let high = max(low + 40, (((known.max() ?? 100) + 5) / 20).rounded(.up) * 20)
        func x(_ index: Int) -> CGFloat { left + (right - left) * CGFloat(index) / CGFloat(max(1, total)) }
        func y(_ bpm: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((bpm - low) / (high - low)) }

        for r in gaps { fill(rect(x(r.lowerBound), top, max(0.4, x(r.upperBound) - x(r.lowerBound)), bottom - top), gapFill) }
        for r in input.poor { hatch(g, rect(x(r.lowerBound), top, max(0.4, x(r.upperBound) - x(r.lowerBound)), bottom - top)) }
        for bpm in stride(from: low, through: high, by: high - low > 100 ? 40 : 20) {
            line(left, y(bpm), right, y(bpm), rule, 0.4)
            text("\(Int(bpm))", left - 2, y(bpm) - 1.6, 8, color: muted, align: .right)
        }
        let seconds = total / max(1, input.rate)
        let step = [1, 5, 10, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200].first { seconds / $0 <= 10 } ?? 14400
        for s in stride(from: 0, through: seconds, by: step) {
            line(x(s * input.rate), bottom, x(s * input.rate), bottom + 1.2, muted, 0.5)
            text(time(s * input.rate), x(s * input.rate), bottom + 2, 8, color: muted, align: .center)
        }

        // one point per 10 s; the line breaks where there is no value
        let path = UIBezierPath()
        var drawing = false
        for bucket in pulse {
            guard let bpm = bucket.bpm else { drawing = false; continue }
            let from = point(x(bucket.range.lowerBound), y(bpm)), to = point(x(bucket.range.upperBound), y(bpm))
            if drawing { path.addLine(to: from) } else { path.move(to: from) }
            path.addLine(to: to)
            drawing = true
        }
        ink.setStroke()
        path.lineWidth = 1
        path.stroke()

        var taken = -CGFloat.infinity // numbers that would cover each other are left out; the line stays
        for place in places {
            let at = x(place.range.lowerBound), color = place.marker == nil ? spotBrown : markerBlue
            line(at, 61, at, bottom, color, 1.2)
            if at - taken >= 5.2 {
                badge(place.number, at, 58.5, color)
                taken = at
            }
        }
    }

    private func table(_ g: CGContext, rows: Range<Int>, top: CGFloat) {
        let columns: [(String, CGFloat)] = [("Nr.", margin + 2), ("Was markiert ist", margin + 12), ("Uhrzeit", margin + 100),
                                            ("Zeit in der Aufzeichnung", margin + 125), ("Puls an der Stelle", margin + 172),
                                            ("Signal an der Stelle", margin + 207), ("Seite", margin + 250)]
        for (title, x) in columns { text(title, x, top + 1.5, 8.5, bold: true) }
        line(margin, top + 7, rightEdge, top + 7, ink, 0.8)
        for (row, n) in rows.enumerated() {
            let place = places[n], at = place.range.lowerBound, y = top + 7 + CGFloat(row) * 6.8
            let bpm = pulse.first { $0.range.contains(at) }?.bpm
            let signal = gaps.contains { $0.contains(at) } ? "Lücke" : input.poor.contains { $0.contains(at) } ? "schlecht" : "brauchbar"
            badge(place.number, columns[0].1 + 2.5, y + 3.4, place.marker == nil ? spotBrown : markerBlue)
            let what = place.marker == nil ? "\(place.title) · von der App" : place.title
            let cells = [what, clock(at), time(at), bpm.map { "\(Int($0.rounded()))" } ?? "–", signal, sheetPage(place).map(String.init) ?? "–"]
            for (cell, column) in zip(cells, columns.dropFirst()) { text(cell, column.1, y + 1.7, 9) }
            line(margin, y + 6.8, rightEdge, y + 6.8, rule, 0.4)
        }
    }

    // MARK: Strips

    /** 30 s around the place in three rows of 10 s. */
    private func strips(_ g: CGContext, _ place: Place, from: Int) {
        let row = 10 * input.rate
        let length = min(3 * row, total)
        text("30 Sekunden um die Stelle · 25 mm/s · 10 mm/mV · Eichzacke = 1 mV · ungefiltert, Nulllinie je Zeile ausgerichtet",
             margin, 28, 9)
        if let spot = place.spot { text("Von der App markiert: " + spot.kind.rule, margin, 32.5, 9, bold: true, color: spotBrown) }
        for n in 0..<(length + row - 1) / row {
            let start = from + n * row
            strip(g, start..<min(start + row, from + length), top: 39 + CGFloat(n) * 50)
        }
    }

    private func strip(_ g: CGContext, _ range: Range<Int>, top: CGFloat) {
        let left = margin + 12, height: CGFloat = 40, width: CGFloat = 250 // 10 s
        func x(_ index: Int) -> CGFloat { left + width * CGFloat(index - range.lowerBound) / CGFloat(10 * input.rate) }

        for i in 0...Int(width + left - margin) {
            line(margin + CGFloat(i), top, margin + CGFloat(i), top + height, i % 5 == 0 ? gridMajor : gridMinor, i % 5 == 0 ? 0.5 : 0.25)
        }
        for i in 0...Int(height) {
            line(margin, top + CGFloat(i), left + width, top + CGFloat(i), i % 5 == 0 ? gridMajor : gridMinor, i % 5 == 0 ? 0.5 : 0.25)
        }

        let present = input.values[range].filter { $0 != ReportInput.missing }.sorted()
        let median = present.isEmpty ? 0 : Int(present[present.count / 2])
        // upside down (strap turned): more room below
        let inverted = !present.isEmpty && median - Int(present[0]) > Int(present[present.count - 1]) - median
        let zero = top + (inverted ? 15 : 25)
        func y(_ value: Int16) -> CGFloat { zero - CGFloat(Int(value) - median) / 100 } // 10 mm per mV

        let pulseShape = UIBezierPath()
        pulseShape.move(to: point(margin + 2, zero))
        for (dx, dy) in [(4, 0), (4, -10), (9, -10), (9, 0), (11, 0)] as [(CGFloat, CGFloat)] {
            pulseShape.addLine(to: point(margin + dx, zero + dy))
        }
        ink.setStroke()
        pulseShape.lineWidth = 0.8
        pulseShape.stroke()

        let trace = UIBezierPath()
        var drawing = false, cut = false
        for i in range {
            let v = input.values[i]
            guard v != ReportInput.missing else { drawing = false; continue }
            let at = y(v)
            cut = cut || at < top || at > top + height
            if drawing { trace.addLine(to: point(x(i), at)) } else { trace.move(to: point(x(i), at)) }
            drawing = true
        }
        g.saveGState()
        g.clip(to: rect(left, top, width, height))
        ink.setStroke()
        trace.lineWidth = 0.7
        trace.lineJoinStyle = .round
        trace.stroke()
        g.restoreGState()

        for gap in gaps where gap.overlaps(range) {
            let part = gap.clamped(to: range)
            let box = rect(x(part.lowerBound), top, x(part.upperBound) - x(part.lowerBound), height)
            fill(box, gapFill)
            if part.count >= 2 * input.rate { text("Lücke, keine Werte", x(part.lowerBound) + 2, top + 17, 9, bold: true) }
        }
        for poor in input.poor where poor.overlaps(range) {
            let part = poor.clamped(to: range)
            let start = x(part.lowerBound), end = x(part.upperBound)
            hatch(g, rect(start, top, end - start, 5))
            line(start, top + 5, end, top + 5, poorLine, 1)
            fill(rect(start + 0.3, top + 5.5, 31, 4.2), .white) // readable over a noisy trace
            text("schlechtes Signal", start + 1, top + 5.8, 8, bold: true, color: poorLine)
        }
        // the app's places: a tinted stretch with a bracket, readable in black and white too
        for place in places where place.marker == nil && place.range.overlaps(range) {
            let part = place.range.clamped(to: range)
            let start = x(part.lowerBound), end = max(x(part.upperBound), start + 1)
            fill(rect(start, top, end - start, height), spotBrown.withAlphaComponent(0.14))
            line(start, top + height - 1, end, top + height - 1, spotBrown, 1.2)
            for (edge, inside) in [(start, place.range.lowerBound), (end, place.range.upperBound - 1)] where range.contains(inside) {
                line(edge, top + height - 4, edge, top + height - 1, spotBrown, 1.2)
            }
            if range.contains(place.range.lowerBound) { badge(place.number, start, top, spotBrown) }
        }
        for place in places where place.marker != nil && range.contains(place.range.lowerBound) {
            let at = x(place.range.lowerBound)
            line(at, top, at, top + height, markerBlue, 1.2)
            badge(place.number, at, top, markerBlue)
        }
        text("\(time(range.lowerBound))", left + 1, top + height - 4.5, 8)
        if cut { text("Ausschlag über den Rand abgeschnitten", left + width, top + height + 1, 7.5, color: muted, align: .right) }
    }

    // MARK: Texts

    private func time(_ index: Int) -> String {
        let s = index / max(1, input.rate)
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    private func clock(_ index: Int) -> String {
        format("HH:mm:ss", input.start.addingTimeInterval(Double(index) / Double(max(1, input.rate))))
    }

    private func date(_ date: Date) -> String { format("dd.MM.yyyy, HH:mm 'Uhr'", date) }

    private func format(_ pattern: String, _ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = pattern
        return f.string(from: date)
    }

    // MARK: Drawing, all in mm

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * mm, y: y * mm) }

    private func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x * mm, y: y * mm, width: width * mm, height: height * mm)
    }

    private func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ color: UIColor, _ width: CGFloat) {
        let path = UIBezierPath()
        path.move(to: point(x1, y1))
        path.addLine(to: point(x2, y2))
        color.setStroke()
        path.lineWidth = width
        path.stroke()
    }

    private func fill(_ area: CGRect, _ color: UIColor) {
        color.setFill()
        UIRectFill(area)
    }

    /** Slanted lines: tells poor signal from a gap also in black and white. */
    private func hatch(_ g: CGContext, _ area: CGRect) {
        g.saveGState()
        g.clip(to: area)
        let path = UIBezierPath()
        for x in stride(from: area.minX - area.height, through: area.maxX, by: 2 * mm) {
            path.move(to: CGPoint(x: x, y: area.maxY))
            path.addLine(to: CGPoint(x: x + area.height, y: area.minY))
        }
        poorLine.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 0.6
        path.stroke()
        g.restoreGState()
    }

    private func badge(_ number: Int, _ x: CGFloat, _ y: CGFloat, _ color: UIColor) {
        color.setFill()
        UIBezierPath(ovalIn: rect(x - 2.5, y - 2.5, 5, 5)).fill()
        text("\(number)", x, y - 1.6, 7.5, bold: true, color: .white, align: .center)
    }

    private func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, bold: Bool = false,
                      color: UIColor = ink, align: NSTextAlignment = .left) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: color,
        ]
        let width = (string as NSString).size(withAttributes: attributes).width
        let shift = align == .right ? width : align == .center ? width / 2 : 0
        (string as NSString).draw(at: CGPoint(x: x * mm - shift, y: y * mm), withAttributes: attributes)
    }
}
