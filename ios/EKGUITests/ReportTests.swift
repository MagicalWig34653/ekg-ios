import PDFKit
import XCTest

/** The PDF report from invented data, checked through its text; no app is launched. */
final class ReportTests: XCTestCase {
    private static let rate = 130

    /** Invented trace: a narrow spike every 0.8 s (75 per minute), with a gap and a marker list as given. */
    private func input(seconds: Int = 120, markers: [Int] = [40, 90], gap: Range<Int>? = 60..<70,
                       poor: Range<Int>? = 100..<110, strap: String = "Beispieldaten") -> ReportInput {
        let rate = Self.rate
        var values = (0..<seconds * rate).map { i -> Int16 in
            let phase = i % 104
            return phase < 3 ? 900 : phase < 40 ? 0 : phase < 60 ? 150 : 0
        }
        if let gap { for i in gap.lowerBound * rate..<gap.upperBound * rate { values[i] = ReportInput.missing } }
        return ReportInput(start: Date(timeIntervalSince1970: 1_798_200_000), strap: strap, rate: rate, values: values,
                           markers: markers.map { $0 * rate }, poor: poor.map { [$0.lowerBound * rate..<$0.upperBound * rate] } ?? [])
    }

    /** Invented beats that look like a curve, faster in the middle; gaps stay, the poor part is noise. */
    private func inventedTrace(like values: [Int16]) -> [Int16] {
        var phase = 0.0
        var noise = SystemRandomNumberGenerator()
        return values.indices.map { i in
            let t = Double(i) / Double(Self.rate)
            let bpm = 68 + 42 * pow(sin(.pi * t / 600), 2) + 3 * sin(t / 7)
            phase = (phase + bpm / 60 / Double(Self.rate)).truncatingRemainder(dividingBy: 1)
            func wave(_ at: Double, _ width: Double, _ height: Double) -> Double { height * exp(-pow((phase - at) / width, 2)) }
            let beat = wave(0.12, 0.025, 110) - wave(0.235, 0.009, 120) + wave(0.26, 0.011, 1150) - wave(0.29, 0.011, 260) + wave(0.55, 0.06, 260)
            let disturbed = (480..<510).contains(Int(t)) ? Double.random(in: -600...600, using: &noise) : Double.random(in: -12...12, using: &noise)
            return values[i] == ReportInput.missing ? ReportInput.missing : Int16(beat + disturbed)
        }
    }

    private func pages(_ input: ReportInput, file: StaticString = #filePath, line: UInt = #line) -> [String] {
        guard let pdf = PDFDocument(data: reportPDF(input)) else {
            XCTFail("not a PDF", file: file, line: line)
            return []
        }
        return (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
    }

    func testOverviewAndOneStripPerMarker() {
        let pages = pages(input())
        XCTAssertEqual(pages.count, 3)
        guard pages.count == 3 else { return }
        for part in ["Übersicht", "Puls über die Aufzeichnung", "0:02:00", "75 / 75", "Lücken", "0:01:00 – 0:01:10",
                     "Schlechtes Signal", "0:01:40 – 0:01:50", "Marker 1", "Marker 2", "BEISPIELDATEN"] {
            XCTAssertTrue(pages[0].contains(part), "\(part) missing on page 1: \(pages[0])")
        }
        XCTAssertTrue(pages[1].contains("Marker 1 bei 0:00:40"), pages[1])
        XCTAssertTrue(pages[2].contains("Marker 2 bei 0:01:30"), pages[2])
        XCTAssertTrue(pages[1].contains("25 mm/s") && pages[1].contains("10 mm/mV"), pages[1])
    }

    func testEveryPageSaysNoMedicalDeviceAndNothingIsJudged() {
        let pages = pages(input(markers: [5, 20, 40, 45, 80, 90, 95, 115, 118]))
        XCTAssertGreaterThan(pages.count, 10, "a long table continues on a second overview page")
        for (n, page) in pages.enumerated() {
            XCTAssertTrue(page.contains("Kein Medizinprodukt"), "page \(n + 1)")
            XCTAssertTrue(page.contains("Seite \(n + 1) von \(pages.count)"), "page \(n + 1)")
            // the one sentence with such a word says that nothing is rated
            let disclaimer = "Stellen ohne Markierung sind nicht als unauffällig bewertet."
            XCTAssertTrue(page.contains(disclaimer), "page \(n + 1)")
            let rest = page.replacingOccurrences(of: disclaimer, with: "").lowercased()
            for word in ["normal", "gefährlich", "unauffällig"] { XCTAssertFalse(rest.contains(word), word) }
        }
    }

    func testGapAndPoorSignalAreNamedOnTheStrip() {
        let pages = pages(input(markers: [65, 105]))
        guard pages.count == 3 else { return XCTFail("\(pages.count) pages") }
        XCTAssertTrue(pages[1].contains("Lücke, keine Werte"), pages[1])
        XCTAssertFalse(pages[1].contains("schlechtes Signal"), pages[1])
        XCTAssertTrue(pages[2].contains("schlechtes Signal"), pages[2])
    }

    func testWithoutMarkersThereAreNoStripsAndItSaysWhy() {
        let pages = pages(input(seconds: 8, markers: [], gap: nil, poor: nil, strap: "Polar H10"))
        XCTAssertEqual(pages.count, 1)
        XCTAssertTrue(pages.first?.contains("keine Marker gesetzt") == true, pages.first ?? "")
        XCTAssertFalse(pages.first?.contains("BEISPIELDATEN") == true)
    }

    /** A marker set while the strap was silent sits right behind the last value; it must still be on its strip. */
    func testMarkerBehindTheLastValueStaysOnTheStrip() {
        let pages = pages(input(seconds: 30, markers: [30], gap: nil, poor: nil))
        XCTAssertTrue(pages.last?.contains("Marker 1 bei 0:00:29") == true, pages.last ?? "")
    }

    /** The contact rule needs 10 s; a shorter recording must not be called fine. */
    func testTooShortForASignalCheckSaysSo() {
        let page = pages(input(seconds: 8, markers: [], gap: nil, poor: nil)).first ?? ""
        XCTAssertTrue(page.contains("nicht geprüft") && !page.contains("100 %"), page)
    }

    private func spot(_ kind: Spot.Kind, at second: Int, seconds: Int = 1, count: Int = 1) -> Spot {
        Spot(kind: kind, range: second * Self.rate..<(second + seconds) * Self.rate, count: count)
    }

    /** Own markers and the app's places are one list by time, and every one of them can be seen on a strip. */
    func testSpotsAreListedNumberedByTimeAndShownOnStrips() {
        var report = input(seconds: 600, markers: [100, 400], gap: nil, poor: nil)
        report.spots = [spot(.earlyBeat, at: 200, count: 3), spot(.longPause, at: 300, seconds: 3),
                        spot(.irregular, at: 450, seconds: 45), spot(.pulseJump, at: 550, seconds: 8)]
        let pages = pages(report)
        XCTAssertEqual(pages.count, 7, "overview and one strip per place")
        guard pages.count == 7 else { return }
        for part in ["Stellen zum Nachschauen", "Dein Marker 1", "Schlag früher als erwartet (3×)", "Lange Pause",
                     "Takt unregelmäßig", "Plötzlicher Pulssprung", "Dein Marker 2", "von der App",
                     "übersehen oder falsch markieren"] {
            XCTAssertTrue(pages[0].contains(part), "\(part) missing on page 1: \(pages[0])")
        }
        XCTAssertFalse(pages[0].contains("sucht keine Stellen"), pages[0])
        XCTAssertTrue(pages[1].contains("Stelle 1 · Dein Marker 1 bei 0:01:40"), pages[1])
        XCTAssertTrue(pages[2].contains("Stelle 2 · Schlag früher als erwartet bei 0:03:20"), pages[2])
        XCTAssertTrue(pages[3].contains("mehr als 2 Sekunden kein Schlag"), pages[3])
        for (n, page) in pages.enumerated() {
            XCTAssertTrue(page.contains("Kein Medizinprodukt"), "page \(n + 1)")
            let rest = page.replacingOccurrences(of: "Stellen ohne Markierung sind nicht als unauffällig bewertet.", with: "")
            for word in ["normal", "gefährlich", "unauffällig"] { XCTAssertFalse(rest.lowercased().contains(word), word) }
        }
    }

    /** A single early beat is one sample for all the app may know; it still has to be seen on the strip. */
    func testASpotWithoutLengthIsStillMarkedOnItsStrip() {
        var report = input(markers: [], gap: nil, poor: nil)
        report.spots = [Spot(kind: .earlyBeat, range: 40 * Self.rate..<40 * Self.rate)]
        XCTAssertGreaterThan(brownPixels(reportPDF(report), page: 1), 200, "tint, bracket and number")
    }

    /** Brown pixels in the strips of a page, below the heading lines. */
    private func brownPixels(_ data: Data, page: Int) -> Int {
        guard let pdf = PDFDocument(data: data), let sheet = pdf.page(at: page) else { return 0 }
        let size = sheet.bounds(for: .mediaBox).size
        let width = Int(size.width), height = Int(size.height)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let g = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            sheet.draw(with: .mediaBox, to: g)
        }
        // memory starts at the top row; 40 mm from the top is below the heading lines
        return (Int(40 * 72 / 25.4)..<height).reduce(0) { sum, y in
            sum + (0..<width).filter { x in
                let at = (y * width + x) * 4
                let r = Int(pixels[at]), g = Int(pixels[at + 1]), b = Int(pixels[at + 2])
                return r - b > 40 && g - b > 20 && r - g > 15 && r - g < 90
            }.count
        }
    }

    func testASpotAlreadyOnAStripGetsNoSecondPage() {
        var report = input(markers: [40], gap: nil, poor: nil)
        report.spots = [spot(.earlyBeat, at: 45), spot(.longPause, at: 100, seconds: 3)]
        XCTAssertEqual(pages(report).count, 3, "overview, the marker with the early beat on it, the pause")
    }

    func testMoreSpotsThanStripPagesAreStillAllInTheTable() {
        var report = input(seconds: 3600, markers: [], gap: nil, poor: nil)
        report.spots = (0..<49).map { spot(.earlyBeat, at: 30 + $0 * 70) }
        let pages = pages(report)
        XCTAssertEqual(pages.count, 3 + 40, "three overview pages and 40 strips")
        XCTAssertTrue(pages.first?.contains("nur die ersten 40") == true, pages.first ?? "")
        XCTAssertTrue(pages.count > 2 && pages[2].contains("Schlag früher als erwartet"), "the table goes on")
    }

    /** No all-clear, and searched-without-result differs from not searched. */
    func testNothingMarkedAndNotSearchedAreSaidDifferently() {
        var report = input(markers: [], gap: nil, poor: nil)
        let nothing = pages(report).first ?? ""
        XCTAssertTrue(nothing.contains("Keine Stellen markiert") && nothing.contains("kann Stellen übersehen"), nothing)
        report.searched = false
        let notSearched = pages(report).first ?? ""
        XCTAssertTrue(notSearched.contains("nicht nach Stellen gesucht"), notSearched)
        XCTAssertFalse(notSearched.contains("Keine Stellen markiert"), notSearched)
    }

    func testStripsShowTheDistanceOfTheBeatsInMilliseconds() {
        let strip = pages(input(markers: [40], gap: nil, poor: nil)).last ?? ""
        XCTAssertTrue(strip.contains("Abstand der Schläge in ms"), strip)
        XCTAssertGreaterThan(strip.components(separatedBy: "800").count, 30, strip) // one beat every 0.8 s
    }

    func testAShortGapIsNamedOnItsStripToo() {
        let strip = pages(input(markers: [65], gap: 65..<66, poor: nil)).last ?? ""
        XCTAssertGreaterThan(strip.components(separatedBy: "Lücke").count, 2, "label and legend: \(strip)")
    }

    /** The total of the tile and the listed times must add up. */
    func testGapTimesAndTotalAgree() {
        var broken = input(markers: [], gap: nil, poor: nil)
        for i in 28 * Self.rate + 60..<33 * Self.rate + 40 { broken.values[i] = ReportInput.missing }
        let page = pages(broken).first ?? ""
        XCTAssertTrue(page.contains("0:00:28 – 0:00:34") && page.contains("0:00:06"), page)
    }

    /** Not a check: leaves an example report next to the screenshots, for the review. */
    func testWritesTheExample() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        let url = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var example = input(seconds: 600, markers: [130, 410], gap: 250..<290, poor: 480..<510)
        example.values = inventedTrace(like: example.values)
        example.spots = [spot(.earlyBeat, at: 190), spot(.longPause, at: 340, seconds: 3)]
        try reportPDF(example).write(to: url.appendingPathComponent("report-example.pdf"))
    }
}
