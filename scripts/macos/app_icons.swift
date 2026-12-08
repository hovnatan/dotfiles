#!/usr/bin/swift
// macOS has no public API to render an app icon for a chosen appearance or in
// the system's Tinted style (NSWorkspace.icon(forFile:) follows AppKit's cached
// process appearance, which lags behind a Light/Dark switch when Hammerspoon
// has no visible window). This uses IconServices and IconFoundation, the
// private frameworks Dock and Finder use, so a macOS release can break it:
// every class and selector it relies on is checked and a missing one exits 1
// naming it. Checked on macOS 27.2.
//
// Usage: app_icons.swift <px> <bundleId>...
// Prints a JSON object mapping "<variant>:<bundleId>" (variants: light, dark,
// tinted-light, tinted-dark) to a Retina (2x) PNG data URL.

import AppKit
import Foundation

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("app_icons: \(message)\n".utf8))
  exit(1)
}

guard CommandLine.arguments.count >= 3,
  let sizePx = Int(CommandLine.arguments[1]),
  sizePx > 0
else {
  fail("usage: app_icons.swift <px> <bundleId>...")
}

for path in [
  "/System/Library/PrivateFrameworks/IconServices.framework",
  "/System/Library/PrivateFrameworks/IconFoundation.framework",
] {
  guard let bundle = Bundle(path: path), bundle.load() else {
    fail("cannot load \(path)")
  }
}

func requireClass(_ name: String) -> NSObject.Type {
  guard let cls = NSClassFromString(name) as? NSObject.Type else {
    fail("missing private class \(name)")
  }
  return cls
}

func method<T>(_ object: NSObject, _ name: String, as _: T.Type) -> (T, Selector) {
  let selector = NSSelectorFromString(name)
  guard object.responds(to: selector) else {
    fail("\(type(of: object)) has no method \(name)")
  }
  return (unsafeBitCast(object.method(for: selector), to: T.self), selector)
}

let iconCls = requireClass("ISIcon")
let descCls = requireClass("ISImageDescriptor")
let colorCls = requireClass("IFColor")

typealias InitURLFn = @convention(c) (AnyObject, Selector, NSURL) -> AnyObject?
typealias InitDescFn = @convention(c) (AnyObject, Selector, CGSize, CGFloat) -> AnyObject?
typealias PrepFn = @convention(c) (AnyObject, Selector, AnyObject) -> Void
typealias CGImgFn = @convention(c) (AnyObject, Selector, AnyObject) -> Unmanaged<CGImage>?
typealias InitCGColorFn = @convention(c) (AnyObject, Selector, CGColor) -> AnyObject?
typealias SetIntFn = @convention(c) (AnyObject, Selector, Int) -> Void
typealias SetObjFn = @convention(c) (AnyObject, Selector, AnyObject?) -> Void

let allocSel = NSSelectorFromString("alloc")
let lightAppearance = 0
let darkAppearance = 1
let defaultVariant = 0
let tintedVariant = 2

func makeTint(r: CGFloat, g: CGFloat, b: CGFloat) -> NSObject {
  let alloc = colorCls.perform(allocSel).takeUnretainedValue() as! NSObject
  let (initColor, sel) = method(alloc, "initWithCGColor:", as: InitCGColorFn.self)
  let cgColor = CGColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
  guard let color = initColor(alloc, sel, cgColor) as? NSObject else {
    fail("IFColor initWithCGColor: returned nil")
  }
  return color
}

// IconServices skips automatic dark-mode synthesis for legacy .icns apps
// (e.g. Slack) at <= 32 pt, falling back to the raw small .icns bitmap.
// Ask at >= 64 pt so every app gets full appearance synthesis, then downscale
// to Retina 2x (sizePx * 2) before encoding PNG.
let renderPt = max(sizePx, 64)
let renderSize = CGSize(width: CGFloat(renderPt), height: CGFloat(renderPt))
let outPx = sizePx * 2

func makeDescriptor(appearance: Int, variant: Int, tint: NSObject?) -> NSObject {
  let alloc = descCls.perform(allocSel).takeUnretainedValue() as! NSObject
  let (initDesc, sel) = method(alloc, "initWithSize:scale:", as: InitDescFn.self)
  guard let desc = initDesc(alloc, sel, renderSize, 2.0) as? NSObject else {
    fail("ISImageDescriptor initWithSize:scale: returned nil")
  }
  let (setApp, appSel) = method(desc, "setAppearance:", as: SetIntFn.self)
  let (setVar, varSel) = method(desc, "setAppearanceVariant:", as: SetIntFn.self)
  setApp(desc, appSel, appearance)
  setVar(desc, varSel, variant)
  if let tint = tint {
    let (setTint, tintSel) = method(desc, "setTintColor:", as: SetObjFn.self)
    setTint(desc, tintSel, tint)
  }
  return desc
}

func downscale(_ cg: CGImage, to px: Int) -> CGImage {
  if cg.width == px && cg.height == px {
    return cg
  }
  guard
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
    let ctx = CGContext(
      data: nil,
      width: px,
      height: px,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
  else {
    fail("failed to create CGContext for downscale")
  }
  ctx.interpolationQuality = .high
  ctx.draw(cg, in: CGRect(x: 0, y: 0, width: px, height: px))
  guard let scaled = ctx.makeImage() else {
    fail("failed to extract downscaled CGImage")
  }
  return scaled
}

// In light tinted mode tintColor colors the tile background behind a light
// glyph; in dark tinted mode the background is dark and tintColor colors the
// foreground glyph, so dark mode takes a lighter warm stone.
let descriptors: [(String, NSObject)] = [
  ("light", makeDescriptor(appearance: lightAppearance, variant: defaultVariant, tint: nil)),
  ("dark", makeDescriptor(appearance: darkAppearance, variant: defaultVariant, tint: nil)),
  (
    "tinted-light",
    makeDescriptor(appearance: lightAppearance, variant: tintedVariant, tint: makeTint(r: 0.42, g: 0.39, b: 0.35))
  ),
  (
    "tinted-dark",
    makeDescriptor(appearance: darkAppearance, variant: tintedVariant, tint: makeTint(r: 0.85, g: 0.81, b: 0.76))
  ),
]

let workspace = NSWorkspace.shared
var result: [String: String] = [:]

for bundleId in CommandLine.arguments.dropFirst(2) {
  guard let appURL = workspace.urlForApplication(withBundleIdentifier: bundleId) else {
    continue
  }
  let alloc = iconCls.perform(allocSel).takeUnretainedValue() as! NSObject
  let (initURL, urlSel) = method(alloc, "initWithURL:", as: InitURLFn.self)
  guard let icon = initURL(alloc, urlSel, appURL as NSURL) as? NSObject else {
    continue
  }
  let (prepare, prepSel) = method(icon, "prepareImageForDescriptor:", as: PrepFn.self)
  let (cgImage, imgSel) = method(icon, "CGImageForDescriptor:", as: CGImgFn.self)
  for (variantName, descriptor) in descriptors {
    prepare(icon, prepSel, descriptor)
    guard let cg = cgImage(icon, imgSel, descriptor)?.takeRetainedValue() else {
      continue
    }
    let rep = NSBitmapImageRep(cgImage: downscale(cg, to: outPx))
    guard let png = rep.representation(using: .png, properties: [:]) else {
      fail("failed to encode \(variantName) PNG for \(bundleId)")
    }
    result["\(variantName):\(bundleId)"] = "data:image/png;base64," + png.base64EncodedString()
  }
}

guard let json = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]),
  let text = String(data: json, encoding: .utf8)
else {
  fail("failed to encode JSON output")
}
print(text)
