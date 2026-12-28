import PDFKit
import XCTest

/** The PDF report from invented data, checked through its text; no app is launched. */
final class ReportTests: XCTestCase {
    private static let rate = 130

    /** Invented trace: a narrow spike every 0.8 s (75 per minute), with a gap and a marker list as given. */
    private func input(seconds: Int = 120, markers: [Int] = [40, 90], gap: Range<Int>? = 60..<70,
                       poor: Range<Int>? = 100..<110, strap: String = "Beispieldaten", stamp: String? = "BEISPIELDATEN") -> ReportInput {
        let rate = Self.rate
        var values = (0..<seconds * rate).map { i -> Int16 in
            let phase = i % 104
            return phase < 3 ? 900 : phase < 40 ? 0 : phase < 60 ? 150 : 0
        }
        if let gap { for i in gap.lowerBound * rate..<gap.upperBound * rate { values[i] = ReportInput.missing } }
        return ReportInput(start: Date(timeIntervalSince1970: 1_798_200_000), strap: strap, rate: rate, values: values,
                           markers: markers.map { $0 * rate }, poor: poor.map { [$0.lowerBound * rate..<$0.upperBound * rate] } ?? [], stamp: stamp)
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
        for part in ["Übersicht", "Puls über die Aufzeichnung", "0:02:00", "75 / 75", "Lücken", "0:01:00 (0:10 lang)",
                     "Schlechtes Signal", "0:01:40 – 0:01:50", "Marker 1", "Marker 2", "BEISPIELDATEN"] {
            XCTAssertTrue(pages[0].contains(part), "\(part) missing on page 1: \(pages[0])")
        }
        XCTAssertTrue(pages[1].contains("Marker 1 bei 0:00:40"), pages[1])
        XCTAssertTrue(pages[2].contains("Marker 2 bei 0:01:30"), pages[2])
        XCTAssertTrue(pages[1].contains("25 mm/s") && pages[1].contains("10 mm/mV"), pages[1])
    }

    func testNoTextRunsOverTheRightMargin() {
        let many = input(seconds: 600, markers: [130], gap: nil, poor: 480..<510)
        var broken = many
        for gap in 0..<8 { for i in (40 + gap * 30) * Self.rate..<(50 + gap * 30) * Self.rate { broken.values[i] = ReportInput.missing } }
        guard let pdf = PDFDocument(data: reportPDF(broken)) else { return XCTFail("not a PDF") }
        for n in 0..<pdf.pageCount {
            let page = pdf.page(at: n)!
            let limit = page.bounds(for: .mediaBox).width - 14 / 25.4 * 72 + 1 // 14 mm margin
            let text = (page.string ?? "") as NSString
            let outside = (0..<text.length).filter { page.characterBounds(at: $0).maxX > limit }
            XCTAssertTrue(outside.isEmpty, "page \(n + 1): \(outside.count) characters over the margin, the first at \"\(text.substring(from: outside.first ?? 0).prefix(30))\"")
        }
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
        let pages = pages(input(seconds: 8, markers: [], gap: nil, poor: nil, strap: "Polar H10", stamp: nil))
        XCTAssertEqual(pages.count, 1)
        XCTAssertTrue(pages.first?.contains("keine Marker gesetzt") == true, pages.first ?? "")
        XCTAssertFalse(pages.first?.contains("BEISPIELDATEN") == true)
    }

    /** Where the values came from is not certain: every page says so, no strap is named. */
    func testUnknownOriginIsStampedOnEveryPage() {
        let pages = pages(input(strap: "Polar H10", stamp: "HERKUNFT UNBEKANNT"))
        XCTAssertEqual(pages.count, 3)
        for page in pages {
            XCTAssertTrue(page.contains("HERKUNFT UNBEKANNT"), page)
            XCTAssertFalse(page.contains("Polar H10") || page.contains("BEISPIELDATEN"), page)
        }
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

    func testAMarkerInAnUncheckedRecordingIsNotCalledUsable() {
        let pages = pages(input(seconds: 8, markers: [4], gap: nil, poor: nil))
        XCTAssertEqual(pages.count, 2)
        guard pages.count == 2 else { return }
        XCTAssertFalse(pages[0].contains("brauchbar\n") || pages[0].contains("keins"), pages[0])
        XCTAssertEqual(pages[0].components(separatedBy: "nicht geprüft").count - 1, 3, "both tiles and the marker row: \(pages[0])")
    }

    func testAShortStripDoesNotPromiseThirtySeconds() {
        let strip = pages(input(seconds: 8, markers: [4], gap: nil, poor: nil)).last ?? ""
        XCTAssertTrue(strip.contains("Ganze Aufzeichnung (8 s)") && !strip.contains("30 Sekunden"), strip)
        XCTAssertTrue(pages(input()).last?.contains("30 Sekunden um die Stelle") == true)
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

    /** The report names a gap with the same numbers as the app: whole seconds, cut off, never rounded up. */
    func testGapTimesMatchTheAppAndAreNotOverstated() {
        var broken = input(markers: [], gap: nil, poor: nil)
        for i in 28 * Self.rate + 60..<33 * Self.rate + 40 { broken.values[i] = ReportInput.missing } // 4.85 s
        let page = pages(broken).first ?? ""
        XCTAssertTrue(page.contains("0:00:28 (0:04 lang)") && page.contains("0:00:04"), page)
        XCTAssertFalse(page.contains("0:00:06"), page)
    }

    func testAGapUnderASecondIsNotCalledZero() {
        var broken = input(markers: [], gap: nil, poor: nil)
        for i in 28 * Self.rate..<28 * Self.rate + 50 { broken.values[i] = ReportInput.missing }
        let page = pages(broken).first ?? ""
        XCTAssertTrue(page.contains("0:00:28 (unter 1 s)") && !page.contains("0:00:00 ("), page)
    }

    /** Not a check: leaves an example report next to the screenshots, for the review. */
    func testWritesTheExample() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        let url = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var example = input(seconds: 600, markers: [130, 410], gap: 250..<290, poor: 480..<510)
        example.values = inventedTrace(like: example.values)
        try reportPDF(example).write(to: url.appendingPathComponent("report-example.pdf"))
    }
}
