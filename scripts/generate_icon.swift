#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate_icon.swift <output.iconset>\n", stderr)
    exit(2)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func renderIcon(size: Int, to url: URL) -> Bool {
    let s = CGFloat(size)
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return false }

    let inset = s * 0.06
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Deep slate-indigo gradient background
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let colors = [
        CGColor(colorSpace: colorSpace, components: [0.09, 0.12, 0.22, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.15, 0.22, 0.40, 1.0])!,
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: 0, y: s),
            end: CGPoint(x: s, y: 0),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle border highlight
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.55, 0.72, 1.0, 0.35])!)
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // Forecasting calibration curve / waveform
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: s * 0.18, y: s * 0.36))
    wave.addLine(to: CGPoint(x: s * 0.34, y: s * 0.44))
    wave.addLine(to: CGPoint(x: s * 0.48, y: s * 0.32))
    wave.addLine(to: CGPoint(x: s * 0.64, y: s * 0.66))
    wave.addLine(to: CGPoint(x: s * 0.80, y: s * 0.58))

    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.32, 0.85, 0.76, 1.0])!)
    ctx.setLineWidth(max(1.5, s * 0.07))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(wave)
    ctx.strokePath()

    // Emerald live status node at tip
    let dotR = s * 0.075
    let dotRect = CGRect(x: s * 0.80 - dotR, y: s * 0.58 - dotR, width: dotR * 2, height: dotR * 2)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.20, 0.90, 0.55, 1.0])!)
    ctx.fillEllipse(in: dotRect)

    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

for (name, px) in specs {
    if !renderIcon(size: px, to: outDir.appendingPathComponent(name)) {
        fputs("Failed to render \(name)\n", stderr)
        exit(1)
    }
}
