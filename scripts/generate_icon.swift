#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let outPNG = args.count > 1 ? args[1] : "icon_1024.png"

let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("Failed to create CGContext")
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Outer macOS squircle background
let insetRect = rect.insetBy(dx: 72, dy: 72)
let bgPath = CGPath(roundedRect: insetRect, cornerWidth: 196, cornerHeight: 196, transform: nil)

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

let bgColors = [
    CGColor(red: 0.12, green: 0.13, blue: 0.21, alpha: 1.0),
    CGColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1.0)
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: 0, y: CGFloat(size)),
        end: CGPoint(x: CGFloat(size), y: 0),
        options: []
    )
}

// Soft indigo-violet corner glow in bottom-right
let glowCenter = CGPoint(x: 690, y: 310)
let glowColors = [
    CGColor(red: 0.44, green: 0.46, blue: 0.98, alpha: 0.34),
    CGColor(red: 0.22, green: 0.68, blue: 0.96, alpha: 0.12),
    CGColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 0.0)
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.55, 1.0]) {
    ctx.drawRadialGradient(glow, startCenter: glowCenter, startRadius: 20, endCenter: glowCenter, endRadius: 460, options: [])
}
ctx.restoreGState()

// Outer hairline rim
ctx.saveGState()
ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
ctx.setLineWidth(6)
ctx.strokePath()
ctx.restoreGState()

// Desktop screen silhouette frame inside squircle
let screenRect = CGRect(x: 196, y: 244, width: 632, height: 536)
let screenPath = CGPath(roundedRect: screenRect, cornerWidth: 74, cornerHeight: 74, transform: nil)
ctx.saveGState()
ctx.addPath(screenPath)
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.045))
ctx.fillPath()
ctx.addPath(screenPath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
ctx.setLineWidth(5)
ctx.strokePath()
ctx.restoreGState()

// Emerging bottom-right Nook drawer card
let drawerRect = CGRect(x: 424, y: 212, width: 420, height: 420)
let drawerPath = CGPath(roundedRect: drawerRect, cornerWidth: 84, cornerHeight: 84, transform: nil)
ctx.saveGState()
ctx.addPath(drawerPath)
ctx.clip()

let cardColors = [
    CGColor(red: 0.34, green: 0.48, blue: 0.98, alpha: 1.0),
    CGColor(red: 0.20, green: 0.72, blue: 0.94, alpha: 1.0)
] as CFArray
if let cardGrad = CGGradient(colorsSpace: colorSpace, colors: cardColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        cardGrad,
        start: CGPoint(x: drawerRect.minX, y: drawerRect.maxY),
        end: CGPoint(x: drawerRect.maxX, y: drawerRect.minY),
        options: []
    )
}

// Clean inbox feed lines inside the drawer card
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.88))
let line1 = CGPath(roundedRect: CGRect(x: drawerRect.minX + 64, y: drawerRect.maxY - 142, width: 224, height: 34), cornerWidth: 17, cornerHeight: 17, transform: nil)
ctx.addPath(line1)
ctx.fillPath()

ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.62))
let line2 = CGPath(roundedRect: CGRect(x: drawerRect.minX + 64, y: drawerRect.maxY - 216, width: 292, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil)
ctx.addPath(line2)
ctx.fillPath()

ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.44))
let line3 = CGPath(roundedRect: CGRect(x: drawerRect.minX + 64, y: drawerRect.maxY - 286, width: 244, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil)
ctx.addPath(line3)
ctx.fillPath()
ctx.restoreGState()

// Glass rim on drawer card
ctx.saveGState()
ctx.addPath(drawerPath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.36))
ctx.setLineWidth(5)
ctx.strokePath()
ctx.restoreGState()

// iOS-style red notification badge on top-right corner of the drawer card
let badgeCenter = CGPoint(x: drawerRect.maxX - 18, y: drawerRect.maxY - 18)
let badgeRadius: CGFloat = 68
let badgeRect = CGRect(
    x: badgeCenter.x - badgeRadius,
    y: badgeCenter.y - badgeRadius,
    width: badgeRadius * 2,
    height: badgeRadius * 2
)
ctx.saveGState()
ctx.setFillColor(CGColor(red: 1.0, green: 0.23, blue: 0.19, alpha: 1.0))
ctx.fillEllipse(in: badgeRect)
ctx.setStrokeColor(CGColor(red: 0.08, green: 0.09, blue: 0.14, alpha: 0.92))
ctx.setLineWidth(14)
ctx.strokeEllipse(in: badgeRect)
ctx.restoreGState()

guard let cgImg = ctx.makeImage() else { fatalError("Failed to create image") }
let rep = NSBitmapImageRep(cgImage: cgImg)
guard let pngData = rep.representation(using: .png, properties: [:]) else { fatalError("Failed to encode PNG") }
try pngData.write(to: URL(fileURLWithPath: outPNG))
print("Generated icon PNG: \(outPNG)")
