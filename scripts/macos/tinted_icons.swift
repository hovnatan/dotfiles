#!/usr/bin/swift
// macOS has no public API to render an app icon in the system's Tinted style
// (IconServices' appearanceVariant=2). This uses IconServices and
// IconFoundation, the private frameworks Dock and Finder use, so a macOS
// release can break it: every class and selector it relies on is checked and a
// missing one exits 1 naming it. Checked on macOS 27.2.
//
// Usage: tinted_icons.swift <px> <bundleId>...
// Prints a JSON object mapping each resolved bundleId to a Retina (2x) PNG
// data URL rendered in Light Tinted Warm Stone.

import AppKit
import Foundation

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("tinted_icons: \(message)\n".utf8))
  exit(1)
}

guard CommandLine.arguments.count >= 3,
  let sizePx = Int(CommandLine.arguments[1]),
  sizePx > 0
else {
  fail("usage: tinted_icons.swift <px> <bundleId>...")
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

func makeWarmStoneTint() -> NSObject {
  let alloc = colorCls.perform(allocSel).takeUnretainedValue() as! NSObject
  let (initColor, sel) = method(alloc, "initWithCGColor:", as: InitCGColorFn.self)
  let cgColor = CGColor(srgbRed: 0.42, green: 0.39, blue: 0.35, alpha: 1.0)
  guard let color = initColor(alloc, sel, cgColor) as? NSObject else {
    fail("IFColor initWithCGColor: returned nil")
  }
  return color
}

let tint = makeWarmStoneTint()
let targetSize = CGSize(width: CGFloat(sizePx), height: CGFloat(sizePx))

func makeDescriptor() -> NSObject {
  let alloc = descCls.perform(allocSel).takeUnretainedValue() as! NSObject
  let (initDesc, sel) = method(alloc, "initWithSize:scale:", as: InitDescFn.self)
  guard let desc = initDesc(alloc, sel, targetSize, 2.0) as? NSObject else {
    fail("ISImageDescriptor initWithSize:scale: returned nil")
  }
  let (setApp, appSel) = method(desc, "setAppearance:", as: SetIntFn.self)
  let (setVar, varSel) = method(desc, "setAppearanceVariant:", as: SetIntFn.self)
  let (setTint, tintSel) = method(desc, "setTintColor:", as: SetObjFn.self)
  // appearance=0 (Light) + appearanceVariant=2 (Tinted) gives consistent
  // midtone Warm Stone icons with crisp light symbols in both Light and Dark HUD.
  setApp(desc, appSel, 0)
  setVar(desc, varSel, 2)
  setTint(desc, tintSel, tint)
  return desc
}

let descriptor = makeDescriptor()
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
  prepare(icon, prepSel, descriptor)
  guard let cg = cgImage(icon, imgSel, descriptor)?.takeRetainedValue() else {
    continue
  }
  let rep = NSBitmapImageRep(cgImage: cg)
  guard let png = rep.representation(using: .png, properties: [:]) else {
    fail("failed to encode PNG for \(bundleId)")
  }
  result[bundleId] = "data:image/png;base64," + png.base64EncodedString()
}

guard let json = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]),
  let text = String(data: json, encoding: .utf8)
else {
  fail("failed to encode JSON output")
}
print(text)
