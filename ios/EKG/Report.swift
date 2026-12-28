import UIKit

/**
 * The PDF report of one recording: overview with the pulse over time, then 30 s of the trace around every marker set by
 * the user. Nothing is searched for and nothing is judged. A4 landscape, strips in true size (25 mm/s, 10 mm/mV),
 * unfiltered. Kept free of the core, so that it can be checked without the app.
 */
struct ReportInput {
    static let missing = Int16.min
    var start: Date
    var strap: String?
    var rate: Int
    /// The whole recording; where nothing was received, [missing].
    var values: [Int16]
    var markers: [Int] // sample indices
    var poor: [Range<Int>] // poor signal, by the contact rule of the core
    var stamp: String? = nil // for values not certainly from a strap, see RecordingSummary.stamp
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
private let gridMinor = UIColor(red: 0.96, green: 0.85, blue: 0.83, alpha: 1)
private let gridMajor = UIColor(red: 0.87, green: 0.62, blue: 0.59, alpha: 1)
private let gapFill = UIColor(white: 0.86, alpha: 1)
private let poorLine = UIColor(red: 0.66, green: 0.40, blue: 0.02, alpha: 1)

private struct Report {
    private let input: ReportInput
    private let total: Int
    private let markers: [Int]
    private let gaps: [Range<Int>]
    private let pulse: [(range: Range<Int>, bpm: Double?)]

    private let firstPageRows = 7
    private let nextPageRows = 21

    init(_ input: ReportInput) {
        self.input = input
        total = input.values.count
        // a marker set while nothing arrived sits right behind the last value
        markers = input.markers.map { [count = input.values.count] in min($0, max(0, count - 1)) }.sorted()
        var gaps: [Range<Int>] = []
        var from: Int?
        for (i, v) in input.values.enumerated() {
            if v == ReportInput.missing { from = from ?? i } else if let f = from { gaps.append(f..<i); from = nil }
        }
        if let from { gaps.append(from..<input.values.count) }
        self.gaps = gaps
        let step = 10 * input.rate
        pulse = stride(from: 0, to: input.values.count, by: step).map { at in
            let range = at..<min(at + step, input.values.count)
            let usable = range.count >= step / 2 && !gaps.contains { $0.overlaps(range) } && !input.poor.contains { $0.overlaps(range) }
            return (range, usable ? Report.beatsPerMinute(input.values[range], rate: input.rate) : nil)
        }
    }

    /**
     * The peaks of the beats: the highest sample over 60 % of the usual deflection, at least 0.3 s apart. The usual
     * deflection is the median over pieces of 2 s, so that one spike of noise does not hide the beats around it.
     */
    static func beats(_ values: ArraySlice<Int16>, rate: Int) -> [Int] {
        let present = values.filter { $0 != ReportInput.missing }.sorted()
        guard !present.isEmpty else { return [] }
        let base = Int(present[present.count / 2])
        var ups: [Int] = [], downs: [Int] = []
        for from in stride(from: values.startIndex, to: values.endIndex, by: 2 * rate) {
            let piece = values[from..<min(from + 2 * rate, values.endIndex)].filter { $0 != ReportInput.missing }
            guard let low = piece.min(), let high = piece.max() else { continue }
            ups.append(Int(high) - base)
            downs.append(base - Int(low))
        }
        let up = ups.sorted()[ups.count / 2], down = downs.sorted()[downs.count / 2]
        let sign = down > up ? -1 : 1 // strap worn upside down
        let peak = max(up, down)
        guard peak >= 200 else { return [] }
        var peaks: [Int] = []
        for i in values.indices where values[i] != ReportInput.missing {
            let height = sign * (Int(values[i]) - base)
            guard Double(height) > 0.6 * Double(peak) else { continue }
            if let last = peaks.last, Double(i - last) <= 0.3 * Double(rate) {
                if height > sign * (Int(values[last]) - base) { peaks[peaks.count - 1] = i }
            } else {
                peaks.append(i)
            }
        }
        return peaks
    }

    /** From the median distance between the peaks. */
    static func beatsPerMinute(_ values: ArraySlice<Int16>, rate: Int) -> Double? {
        let peaks = beats(values, rate: rate)
        guard peaks.count >= 4 else { return nil }
        let distances = zip(peaks.dropFirst(), peaks).map { $0 - $1 }.sorted()
        return 60 * Double(rate) / Double(distances[distances.count / 2])
    }

    // MARK: Pages

    private var overviewPages: Int { 1 + max(0, markers.count - firstPageRows + nextPageRows - 1) / nextPageRows }
    private var pageCount: Int { overviewPages + markers.count }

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
            for first in stride(from: firstPageRows, to: markers.count, by: nextPageRows) {
                newPage("EKG-Aufzeichnung · Übersicht (Fortsetzung)")
                table(pdf.cgContext, rows: first..<min(first + nextPageRows, markers.count), top: 34)
            }
            for n in markers.indices {
                newPage("Marker \(n + 1) bei \(time(markers[n])) · \(clock(markers[n]))")
                strips(pdf.cgContext, marker: n)
            }
        }
    }

    private func header(_ title: String) {
        text(title, margin, 11, 15, bold: true)
        let source = switch input.stamp {
        case nil: input.strap ?? "Gurt unbekannt"
        case "BEISPIELDATEN": "BEISPIELDATEN, kein EKG eines Menschen"
        case let stamp?: stamp
        }
        text("Aufgezeichnet \(date(input.start)) · \(source) · 1 Ableitung · \(input.rate) Werte je Sekunde", margin, 19, 8.5)
        text("Name: ______________________   geb.: ____________", rightEdge, 19, 8.5, align: .right)
        line(margin, 25, rightEdge, 25, ink, 1)
    }

    private func footer(_ number: Int) {
        line(margin, 193, rightEdge, 193, rule, 0.5)
        let stamp = input.stamp.map { $0 + " · " } ?? ""
        text("\(stamp)Kein Medizinprodukt. Keine Diagnose, kein Ersatz für ärztliche Untersuchung. Bei Beschwerden zum Arzt, im Notfall 112.",
             margin, 195, 8, color: muted)
        text("Markiert sind nur Stellen, die du selbst gesetzt hast. Stellen ohne Markierung sind nicht als unauffällig bewertet.",
             margin, 199, 8, color: muted)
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
        let tiles = [("Dauer", time(total)), ("Puls Mittel", mean), ("Puls min / max", span), ("Brauchbares Signal", unchecked ? "nicht geprüft" : "\(usable) %"),
                     ("Lücken", lost == 0 ? "keine" : lost < input.rate ? "unter 1 s" : time(lost)),
                     ("Schlechtes Signal", poorSeconds == 0 ? (unchecked ? "nicht geprüft" : "keins") : time((poorSeconds + input.rate - 1) / input.rate * input.rate)),
                     ("Marker", "\(markers.count)")]
        let width = (rightEdge - margin - 6 * 3) / 7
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

        if markers.isEmpty {
            text("Du hast keine Marker gesetzt. Deshalb enthält dieser Bericht keine Kurvenstreifen.", margin, 120, 11, bold: true)
            text("Die App sucht selbst keine Stellen. Die vollständige Kurve steht in der exportierten EDF+-Datei.", margin, 127, 10)
        } else {
            table(g, rows: 0..<min(firstPageRows, markers.count), top: 114)
        }

        text("Marker hast du selbst gesetzt, die App sucht keine Stellen.", margin, 169.5, 8.5)
        text("Puls je 10 s; in einem Abschnitt mit Lücke oder schlechtem Signal gibt es keinen Wert, dort ist die Linie unterbrochen.",
             margin, 174, 8.5)
        text("Grau = Lücke (keine Werte empfangen). Schraffiert = schlechtes Signal (flach oder stark verrauscht).", margin, 178.5, 8.5)
        if !gaps.isEmpty { text("Lücken: " + list(gaps) { "\(time($0.lowerBound)) (\(length($0.count)))" }, margin, 183, 8.5) }
        if !input.poor.isEmpty {
            let poor = list(input.poor) { "\(time($0.lowerBound)) – \(time(endSecond($0) * input.rate))" }
            text("Schlechtes Signal: " + poor, margin, 187.5, 8.5)
        }
    }

    private func list(_ ranges: [Range<Int>], _ name: (Range<Int>) -> String) -> String {
        let shown = ranges.prefix(6).map(name).joined(separator: ", ")
        return ranges.count > 6 ? "\(shown) und \(ranges.count - 6) weitere (im Pulsverlauf zu sehen)" : shown
    }

    private func endSecond(_ range: Range<Int>) -> Int { (range.upperBound + input.rate - 1) / input.rate }

    /// As the app says it: whole seconds, cut off.
    private func length(_ samples: Int) -> String {
        let s = samples / max(1, input.rate)
        return s == 0 ? "unter 1 s" : String(format: "%d:%02d lang", s / 60, s % 60)
    }

    private func chart(_ g: CGContext) {
        let left = margin + 10, right = rightEdge - 6, top: CGFloat = 65, bottom: CGFloat = 104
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

        for (n, at) in markers.enumerated() {
            line(x(at), 61, x(at), bottom, markerBlue, 1.2)
            badge(n + 1, x(at), 58.5)
        }
    }

    /// The contact rule needs 10 s; until then nothing is called good.
    private var unchecked: Bool { total < 10 * input.rate }

    private func table(_ g: CGContext, rows: Range<Int>, top: CGFloat) {
        let columns: [(String, CGFloat)] = [("Nr.", margin + 2), ("Uhrzeit", margin + 32), ("Zeit in der Aufzeichnung", margin + 62),
                                            ("Puls an der Stelle", margin + 120), ("Signal an der Stelle", margin + 165),
                                            ("Seite", margin + 250)]
        for (title, x) in columns { text(title, x, top + 1.5, 8.5, bold: true) }
        line(margin, top + 7, rightEdge, top + 7, ink, 0.8)
        for (row, n) in rows.enumerated() {
            let at = markers[n], y = top + 7 + CGFloat(row) * 6.8
            let bpm = pulse.first { $0.range.contains(at) }?.bpm
            let signal = gaps.contains { $0.contains(at) } ? "Lücke" : input.poor.contains { $0.contains(at) } ? "schlecht" : unchecked ? "nicht geprüft" : "brauchbar"
            badge(n + 1, columns[0].1 + 2.5, y + 3.4)
            let cells = [clock(at), time(at), bpm.map { "\(Int($0.rounded()))" } ?? "–", signal, "\(overviewPages + n + 1)"]
            for (cell, column) in zip(cells, columns.dropFirst()) { text(cell, column.1, y + 1.7, 9) }
            text("Marker \(n + 1)", columns[0].1 + 6, y + 1.7, 9)
            line(margin, y + 6.8, rightEdge, y + 6.8, rule, 0.4)
        }
    }

    // MARK: Strips

    /** 30 s around the marker in three rows of 10 s. */
    private func strips(_ g: CGContext, marker: Int) {
        let row = 10 * input.rate
        let length = min(3 * row, total)
        let from = max(0, min(markers[marker] - length / 2, total - length))
        let shown = length < 3 * row ? "Ganze Aufzeichnung (\(total / input.rate) s)" : "30 Sekunden um die Stelle"
        text("\(shown) · 25 mm/s · 10 mm/mV · Eichzacke = 1 mV · Zahlen unter der Kurve = Abstand der Schläge in ms",
             margin, 28, 9)
        text("Ungefiltert, Nulllinie je Zeile ausgerichtet. Farbig und geklammert: 3 s vor und nach deinem Marker.", margin, 32, 9)
        let at = markers[marker]
        let place = max(from, at - 3 * input.rate)..<min(from + length, at + 3 * input.rate + 1)
        let intervals = distances(from..<from + length)
        for n in 0..<(length + row - 1) / row {
            let start = from + n * row
            strip(g, start..<min(start + row, from + length), top: 39 + CGFloat(n) * 49, number: marker + 1, place: place,
                  intervals: intervals)
        }
        var legend: [String] = []
        if gaps.contains(where: { $0.overlaps(from..<from + length) }) { legend.append("Grau = Lücke (keine Werte empfangen).") }
        if input.poor.contains(where: { $0.overlaps(from..<from + length) }) {
            legend.append("Schraffiert = schlechtes Signal (flach oder stark verrauscht).")
        }
        if !legend.isEmpty { text(legend.joined(separator: " ") + " Dort stehen keine Abstände.", margin, 187, 8.5) }
    }

    /** Distances between neighbouring beats; none across a gap or poor signal. */
    private func distances(_ range: Range<Int>) -> [(middle: Int, ms: Int)] {
        let peaks = Report.beats(input.values[range], rate: input.rate)
        return zip(peaks, peaks.dropFirst()).compactMap { a, b in
            let span = a..<b + 1
            guard !gaps.contains(where: { $0.overlaps(span) }), !input.poor.contains(where: { $0.overlaps(span) }) else { return nil }
            return ((a + b) / 2, Int((Double(b - a) * 1000 / Double(input.rate)).rounded()))
        }
    }

    private func strip(_ g: CGContext, _ range: Range<Int>, top: CGFloat, number: Int, place: Range<Int>,
                       intervals: [(middle: Int, ms: Int)]) {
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

        // the place of the marker, behind the trace
        let marked = place.clamped(to: range)
        if !marked.isEmpty { fill(rect(x(marked.lowerBound), top, x(marked.upperBound) - x(marked.lowerBound), height),
                                  markerBlue.withAlphaComponent(0.13)) }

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
            // a short gap gets the short word, on white so that it reads next to the trace
            let wide = CGFloat(part.count) * 25 / CGFloat(input.rate) >= 34
            let middle = (x(part.lowerBound) + x(part.upperBound)) / 2
            let half: CGFloat = wide ? 17 : 5.5
            fill(rect(middle - half, top + 16.6, 2 * half, 4.8), .white)
            text(wide ? "Lücke, keine Werte" : "Lücke", middle, top + 17, 9, bold: true, align: .center)
        }
        for poor in input.poor where poor.overlaps(range) {
            let part = poor.clamped(to: range)
            let start = x(part.lowerBound), end = x(part.upperBound)
            hatch(g, rect(start, top, end - start, 5))
            line(start, top + 5, end, top + 5, poorLine, 1)
            fill(rect(start + 0.3, top + 5.5, 31, 4.2), .white) // readable over a noisy trace
            text("schlechtes Signal", start + 1, top + 5.8, 8, bold: true, color: poorLine)
        }
        // bracket above the place: seen in black and white too
        if !marked.isEmpty {
            let start = x(marked.lowerBound), end = x(marked.upperBound)
            line(start, top - 1, end, top - 1, markerBlue, 1.2)
            if marked.lowerBound == place.lowerBound {
                line(start, top - 1, start, top + 2, markerBlue, 1.2)
                badge(number, start + 3.5, top + 2)
            }
            if marked.upperBound == place.upperBound { line(end, top - 1, end, top + 2, markerBlue, 1.2) }
        }
        for interval in intervals where range.contains(interval.middle) {
            let inPlace = place.contains(interval.middle)
            text("\(interval.ms)", x(interval.middle), top + height + 0.8, 7, bold: inPlace, color: inPlace ? ink : muted, align: .center)
        }
        text("\(time(range.lowerBound))", left + 1, top + height - 4.5, 8)
        if cut { text("Ausschlag über den Rand abgeschnitten", left + width, top + height + 4, 7.5, color: muted, align: .right) }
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

    private func badge(_ number: Int, _ x: CGFloat, _ y: CGFloat) {
        markerBlue.setFill()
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
