// Redraws the app icon (own drawing: one ECG spike on a dot matrix) in its three looks: cd ios && swift icon.swift
// The PNGs in the asset catalog are the approved originals; this script differs from them in antialiasing only.
import AppKit

let lit: Set = ["0,6", "1,6", "2,6", "3,6", "3,5", "3,4", "3,3", "4,2", "5,3",
                "5,4", "5,5", "5,6", "5,7", "6,7", "6,8", "7,6", "8,6", "9,6"] // column,row from the top left
let peak = "4,1"
let looks: [(name: String, ground: Int, off: Int, on: Int, tip: Int)] = [
    ("light", 0xe3e5e9, 0xc6c9cf, 0x17181a, 0xff6a1a),
    ("dark", 0x111214, 0x2c2e32, 0xf3f3f1, 0xff6a1a),
    ("tinted", 0x000000, 0x2a2a2a, 0xffffff, 0xffffff),
]
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

for look in looks {
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func fill(_ hex: Int) {
        func part(_ shift: Int) -> CGFloat { CGFloat((hex >> shift) & 0xff) / 255 }
        ctx.setFillColor(CGColor(colorSpace: srgb, components: [part(16), part(8), part(0), 1])!)
    }
    ctx.scaleBy(x: 5.12, y: -5.12) // drawn on a 200 x 200 grid, y downwards
    ctx.translateBy(x: 0, y: -200)
    fill(look.ground)
    ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    for x in 0..<10 {
        for y in 0..<10 {
            let dot = "\(x),\(y)"
            let radius = dot == peak || lit.contains(dot) ? 5.4 : 2.6
            fill(dot == peak ? look.tip : lit.contains(dot) ? look.on : look.off)
            ctx.fillEllipse(in: CGRect(x: 35.2 + 14.4 * Double(x) - radius, y: 35.2 + 14.4 * Double(y) - radius,
                                       width: 2 * radius, height: 2 * radius))
        }
    }
    let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "EKG/Assets.xcassets/AppIcon.appiconset/icon-\(look.name).png"))
}
