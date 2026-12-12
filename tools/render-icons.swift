import AppKit

let args = CommandLine.arguments
guard args.count == 6 else {
    fputs("usage: render-icons.swift source.png appicon-dir mark.png web.png apple-touch.png\n", stderr)
    exit(1)
}

let source = URL(fileURLWithPath: args[1])
guard let file = try? Data(contentsOf: source),
      let image = NSBitmapImageRep(data: file) else {
    fatalError("cannot load \(source.path)")
}

let width = image.pixelsWide
let height = image.pixelsHigh
guard width > 0, height > 0 else { fatalError("empty source") }

func bitmap(_ pixelsWide: Int, _ pixelsHigh: Int) -> NSBitmapImageRep {
    NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelsWide,
        pixelsHigh: pixelsHigh,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: pixelsWide * 4,
        bitsPerPixel: 32
    )!
}

let canvas = bitmap(width, height)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()
image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
NSGraphicsContext.restoreGraphicsState()

let bytes = canvas.bitmapData!
let count = width * height

func offset(_ i: Int) -> Int { i * 4 }

func nearWhite(_ i: Int) -> Bool {
    let o = offset(i)
    return bytes[o] > 242 && bytes[o + 1] > 242 && bytes[o + 2] > 242
}

func lightFringe(_ i: Int) -> Bool {
    let o = offset(i)
    return bytes[o] > 200 && bytes[o + 1] > 200 && bytes[o + 2] > 200
}

var margin = [Bool](repeating: false, count: count)
var queue = [Int]()
queue.reserveCapacity((width + height) * 2)

func seed(_ i: Int) {
    if margin[i] || !nearWhite(i) { return }
    margin[i] = true
    queue.append(i)
}

for x in 0..<width {
    seed(x)
    seed((height - 1) * width + x)
}
for y in 0..<height {
    seed(y * width)
    seed(y * width + width - 1)
}

func neighbors(_ i: Int) -> [Int] {
    let x = i % width
    let y = i / width
    var next = [Int]()
    if x > 0 { next.append(i - 1) }
    if x + 1 < width { next.append(i + 1) }
    if y > 0 { next.append(i - width) }
    if y + 1 < height { next.append(i + width) }
    return next
}

var cursor = 0
while cursor < queue.count {
    let i = queue[cursor]
    cursor += 1
    for next in neighbors(i) { seed(next) }
}

var grew = true
while grew {
    grew = false
    var extra = [Int]()
    for i in 0..<count where margin[i] {
        for next in neighbors(i) where !margin[next] && lightFringe(next) {
            extra.append(next)
        }
    }
    for i in extra where !margin[i] {
        margin[i] = true
        grew = true
    }
}

var nearMargin = margin
for _ in 0..<8 {
    var extra = [Int]()
    for i in 0..<count where nearMargin[i] {
        for next in neighbors(i) where !nearMargin[next] { extra.append(next) }
    }
    for i in extra { nearMargin[i] = true }
}
var platePixels = [Int]()
platePixels.reserveCapacity(count / 4)
for i in 0..<count where !nearMargin[i] {
    let o = offset(i)
    let r = Int(bytes[o]), g = Int(bytes[o + 1]), b = Int(bytes[o + 2])
    guard r < 90, b > r + 40, b > g, b > 160 else { continue }
    platePixels.append(i)
}
guard !platePixels.isEmpty else { fatalError("could not find the icon plate") }
var buckets: [Int: Int] = [:]
for i in platePixels {
    let o = offset(i)
    let key = (Int(bytes[o]) / 2) << 16 | (Int(bytes[o + 1]) / 2) << 8 | (Int(bytes[o + 2]) / 2)
    buckets[key, default: 0] += 1
}
let plateKey = buckets.max { $0.value < $1.value }!.key
let plate = (
    UInt8(((plateKey >> 16) & 0xff) * 2 + 1),
    UInt8(((plateKey >> 8) & 0xff) * 2 + 1),
    UInt8((plateKey & 0xff) * 2 + 1)
)

for _ in 0..<10 {
    var extra = [Int]()
    for i in 0..<count where margin[i] {
        for next in neighbors(i) where !margin[next] { extra.append(next) }
    }
    for i in extra { margin[i] = true }
}

var minX = width, minY = height, maxX = 0, maxY = 0
for i in 0..<count where !margin[i] {
    let x = i % width
    let y = i / width
    if x < minX { minX = x }
    if y < minY { minY = y }
    if x > maxX { maxX = x }
    if y > maxY { maxY = y }
}
guard maxX >= minX, maxY >= minY else { fatalError("icon plate is empty") }

let contentWidth = maxX - minX + 1
let contentHeight = maxY - minY + 1
let side = max(contentWidth, contentHeight)
var originX = minX - (side - contentWidth) / 2
var originY = minY - (side - contentHeight) / 2
originX = max(0, min(originX, width - side))
originY = max(0, min(originY, height - side))
let cropSide = min(side, width - originX, height - originY)

for i in 0..<count where margin[i] {
    let o = offset(i)
    bytes[o] = plate.0
    bytes[o + 1] = plate.1
    bytes[o + 2] = plate.2
    bytes[o + 3] = 255
}

let master = bitmap(1024, 1024)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: master)
NSColor(srgbRed: CGFloat(plate.0) / 255, green: CGFloat(plate.1) / 255, blue: CGFloat(plate.2) / 255, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()
canvas.draw(
    in: NSRect(x: 0, y: 0, width: 1024, height: 1024),
    from: NSRect(x: originX, y: height - originY - cropSide, width: cropSide, height: cropSide),
    operation: .copy,
    fraction: 1,
    respectFlipped: false,
    hints: [.interpolation: NSImageInterpolation.high]
)
NSGraphicsContext.restoreGraphicsState()

func write(_ pixels: Int, to url: URL) {
    let scaled = bitmap(pixels, pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: scaled)
    master.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    let dest = scaled.bitmapData!
    let edge = max(1, pixels / 256)
    for y in 0..<pixels {
        for x in 0..<pixels where x < edge || y < edge || x >= pixels - edge || y >= pixels - edge {
            let o = (y * pixels + x) * 4
            dest[o] = plate.0
            dest[o + 1] = plate.1
            dest[o + 2] = plate.2
            dest[o + 3] = 255
        }
    }
    for i in 0..<(pixels * pixels) {
        dest[i * 4 + 3] = 255
    }
    try! scaled.representation(using: .png, properties: [:])!.write(to: url)
}

let appicon = URL(fileURLWithPath: args[2], isDirectory: true)
for size in [16, 32, 64, 128, 256, 512, 1024] {
    write(size, to: appicon.appendingPathComponent("icon_\(size).png"))
}
write(1024, to: URL(fileURLWithPath: args[3]))
write(512, to: URL(fileURLWithPath: args[4]))
write(180, to: URL(fileURLWithPath: args[5]))
fputs("plate \(plate) crop \(cropSide) at \(originX),\(originY)\n", stderr)
