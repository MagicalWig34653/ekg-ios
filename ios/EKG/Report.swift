import Foundation

struct ReportInput {
    static let missing = Int16.min
    var start: Date
    var strap: String?
    var rate: Int
    var values: [Int16]
    var markers: [Int]
    var poor: [Range<Int>]
}

func reportPDF(_ input: ReportInput) -> Data { Data() }
