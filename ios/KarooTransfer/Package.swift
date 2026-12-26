// swift-tools-version: 5.9
import PackageDescription

// The iPhone's side of the transfer from the Karoo. Its own package, so that its tests run on the Mac against the real server
// of the Karoo (karoo/transfer), without a simulator: tools/transfer-test.sh.
let package = Package(
    name: "KarooTransfer",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "KarooTransfer", targets: ["KarooTransfer"])],
    targets: [
        .target(name: "KarooTransfer"),
        .testTarget(name: "KarooTransferTests", dependencies: ["KarooTransfer"]),
    ]
)
