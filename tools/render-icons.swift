import AppKit

let args = CommandLine.arguments
guard args.count == 6 else {
    fputs("usage: render-icons.swift source.png appicon-dir mark.png web.png apple-touch.png\n", stderr)
    exit(1)
}

let source = URL(fileURLWithPath: args[1])
guard let image = NSImage(contentsOf: source) else { fatalError("cannot load \(source.path)") }

let canvas = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvas,
    pixelsHigh: canvas,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: canvas * 4,
    bitsPerPixel: 32
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: canvas, height: canvas).fill()
image.draw(in: NSRect(x: 0, y: 0, width: canvas, height: canvas))
NSGraphicsContext.restoreGraphicsState()

let bytes = rep.bitmapData!
let count = canvas * canvas

func isMargin(_ i: Int) -> Bool {
    let o = i * 4
    return bytes[o] > 235 && bytes[o + 1] > 235 && bytes[o + 2] > 235
}

var minX = canvas, minY = canvas, maxX = 0, maxY = 0
for i in 0..<count where !isMargin(i) {
    let x = i % canvas
    let y = i / canvas
    if x < minX { minX = x }
    if y < minY { minY = y }
    if x > maxX { maxX = x }
    if y > maxY { maxY = y }
}

let side = max(maxX - minX, maxY - minY) + 1
let originX = minX + (maxX - minX) / 2 - side / 2
let originY = minY + (maxY - minY) / 2 - side / 2

let fitted = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvas,
    pixelsHigh: canvas,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: canvas * 4,
    bitsPerPixel: 32
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: fitted)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: canvas, height: canvas).fill()
rep.draw(
    in: NSRect(x: 0, y: 0, width: canvas, height: canvas),
    from: NSRect(x: originX, y: canvas - originY - side, width: side, height: side),
    operation: .copy,
    fraction: 1,
    respectFlipped: false,
    hints: [.interpolation: NSImageInterpolation.high]
)
NSGraphicsContext.restoreGraphicsState()

let fittedBytes = fitted.bitmapData!
func fittedMargin(_ i: Int) -> Bool {
    let o = i * 4
    return fittedBytes[o] > 235 && fittedBytes[o + 1] > 235 && fittedBytes[o + 2] > 235
}

var outside = [Bool](repeating: false, count: count)
var queue = [Int]()
queue.reserveCapacity(canvas * 4)
func seed(_ i: Int) {
    if outside[i] || !fittedMargin(i) { return }
    outside[i] = true
    queue.append(i)
}
for x in 0..<canvas {
    seed(x)
    seed((canvas - 1) * canvas + x)
}
for y in 0..<canvas {
    seed(y * canvas)
    seed(y * canvas + canvas - 1)
}
var cursor = 0
while cursor < queue.count {
    let i = queue[cursor]
    cursor += 1
    let x = i % canvas
    let y = i / canvas
    if x > 0 { seed(i - 1) }
    if x + 1 < canvas { seed(i + 1) }
    if y > 0 { seed(i - canvas) }
    if y + 1 < canvas { seed(i + canvas) }
}

var margin = outside

var redR = 0, redG = 0, redB = 0, redN = 0
for i in 0..<count where !outside[i] && !fittedMargin(i) {
    let o = i * 4
    let r = Int(fittedBytes[o]), g = Int(fittedBytes[o + 1]), b = Int(fittedBytes[o + 2])
    if r > 180 && g < 90 && b < 110 {
        redR += r
        redG += g
        redB += b
        redN += 1
        if redN > 4000 { break }
    }
}
guard redN > 0 else { fatalError("could not find the red plate") }
let plate = (UInt8(redR / redN), UInt8(redG / redN), UInt8(redB / redN))

func neighbors(_ i: Int) -> [Int] {
    let x = i % canvas
    let y = i / canvas
    var next = [Int]()
    if x > 0 { next.append(i - 1) }
    if x + 1 < canvas { next.append(i + 1) }
    if y > 0 { next.append(i - canvas) }
    if y + 1 < canvas { next.append(i + canvas) }
    return next
}

var plateQueue = [Int]()
for i in 0..<count where outside[i] { plateQueue.append(i) }
cursor = 0
while cursor < plateQueue.count {
    let i = plateQueue[cursor]
    cursor += 1
    for next in neighbors(i) where !outside[next] && !fittedMargin(next) {
        outside[next] = true
        plateQueue.append(next)
    }
}

for _ in 0..<8 {
    var grow = [Int]()
    for i in 0..<count where margin[i] {
        for next in neighbors(i) where !margin[next] {
            let o = next * 4
            if fittedBytes[o] > 180 && fittedBytes[o + 1] > 180 && fittedBytes[o + 2] > 180 {
                grow.append(next)
            }
        }
    }
    for i in grow { margin[i] = true }
}

func paint(clearMargin: Bool) -> NSBitmapImageRep {
    let copy = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: canvas,
        pixelsHigh: canvas,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: canvas * 4,
        bitsPerPixel: 32
    )!
    memcpy(copy.bitmapData, fittedBytes, canvas * canvas * 4)
    let dest = copy.bitmapData!
    for i in 0..<count where (clearMargin ? margin[i] : outside[i]) {
        let o = i * 4
        if clearMargin {
            dest[o] = 0
            dest[o + 1] = 0
            dest[o + 2] = 0
            dest[o + 3] = 0
        } else {
            dest[o] = plate.0
            dest[o + 1] = plate.1
            dest[o + 2] = plate.2
            dest[o + 3] = 255
        }
    }
    return copy
}

let opaque = paint(clearMargin: false)
let clear = paint(clearMargin: true)

func write(_ sourceRep: NSBitmapImageRep, pixels: Int, to url: URL) {
    let scaled = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: pixels * 4,
        bitsPerPixel: 32
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: scaled)
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: pixels, height: pixels).fill()
    sourceRep.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    try! scaled.representation(using: .png, properties: [:])!.write(to: url)
}

let appicon = URL(fileURLWithPath: args[2], isDirectory: true)
for size in [16, 32, 64, 128, 256, 512, 1024] {
    write(opaque, pixels: size, to: appicon.appendingPathComponent("icon_\(size).png"))
}
write(clear, pixels: 1024, to: URL(fileURLWithPath: args[3]))
write(clear, pixels: 512, to: URL(fileURLWithPath: args[4]))
write(opaque, pixels: 180, to: URL(fileURLWithPath: args[5]))
