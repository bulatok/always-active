// Собирает macOS-иконку .icns из исходного квадратного изображения:
// вписывает рисунок в стандартную плитку со скруглёнными углами и
// прозрачными полями, затем упаковывает PNG-размеры в контейнер ICNS.
//
// Использование: swift tools/make_icon.swift <source-image> <output.icns> [master.png]

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    FileHandle.standardError.write(Data("usage: make_icon <source> <output.icns> [master.png]\n".utf8))
    exit(1)
}

let sourceURL = URL(fileURLWithPath: arguments[1])
let outputURL = URL(fileURLWithPath: arguments[2])

guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
else {
    FileHandle.standardError.write(Data("не удалось прочитать исходное изображение\n".utf8))
    exit(2)
}

let colorSpace = CGColorSpaceCreateDeviceRGB()

func makeContext(size: Int) -> CGContext? {
    CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
}

// MARK: - Мастер 1024×1024: рисунок в плитке со скруглёнными углами

let canvas = 1024
let content = 824.0
let inset = (Double(canvas) - content) / 2.0
let cornerRadius = content * 0.2237

guard let masterContext = makeContext(size: canvas) else { exit(3) }
masterContext.interpolationQuality = .high
masterContext.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))

let contentRect = CGRect(x: inset, y: inset, width: content, height: content)
masterContext.saveGState()
masterContext.addPath(CGPath(
    roundedRect: contentRect,
    cornerWidth: cornerRadius,
    cornerHeight: cornerRadius,
    transform: nil
))
masterContext.clip()
masterContext.draw(image, in: contentRect)
masterContext.restoreGState()

guard let master = masterContext.makeImage() else { exit(4) }

func pngData(of image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data as CFMutableData,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
}

func scaledPNG(from image: CGImage, size: Int) -> Data? {
    guard let context = makeContext(size: size) else { return nil }
    context.interpolationQuality = .high
    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let scaled = context.makeImage() else { return nil }
    return pngData(of: scaled)
}

if arguments.count >= 4 {
    let masterURL = URL(fileURLWithPath: arguments[3])
    if let data = pngData(of: master) {
        try? data.write(to: masterURL)
    }
}

// MARK: - Упаковка ICNS

let entries: [(type: String, size: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

var body = Data()
for entry in entries {
    guard let data = scaledPNG(from: master, size: entry.size) else {
        FileHandle.standardError.write(Data("не удалось отрисовать размер \(entry.size)\n".utf8))
        exit(5)
    }
    guard let type = entry.type.data(using: .ascii) else { exit(5) }
    body.append(type)
    var length = UInt32(data.count + 8).bigEndian
    body.append(Data(bytes: &length, count: 4))
    body.append(data)
}

var container = Data()
container.append(Data("icns".utf8))
var total = UInt32(body.count + 8).bigEndian
container.append(Data(bytes: &total, count: 4))
container.append(body)

do {
    try container.write(to: outputURL)
} catch {
    FileHandle.standardError.write(Data("не удалось записать icns: \(error)\n".utf8))
    exit(6)
}

FileHandle.standardError.write(Data("готово: \(outputURL.path)\n".utf8))
