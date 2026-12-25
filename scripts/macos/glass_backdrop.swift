// The Liquid Glass behind Hammerspoon 2's panels, which has no glass of its own and loads
// no native modules: a click-through window one level below theirs, moved and hidden by
// what glass.js writes to stdin, a JSON object a line:
//
//   {"cmd":"place","x":0,"y":0,"w":868,"h":557,"radius":20.5}  from the top left of the
//   {"cmd":"show"}                                             primary screen
//   {"cmd":"hide"}
//
// place puts it there transparent, so that show has only that to change and takes effect
// in the frame the panel's page does: put up at show, it came two frames later.
//
// It ends when stdin closes, and so with Hammerspoon. A line it cannot read ends it with
// a message. Built by build_glass_backdrop.sh.
import AppKit

struct Command: Decodable {
  let cmd: String
  let x, y, w, h, radius: CGFloat?
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("glass_backdrop: \(message)\n".utf8))
  exit(1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let panel = NSPanel(
  contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.isOpaque = false
panel.backgroundColor = .clear
panel.hasShadow = true
panel.ignoresMouseEvents = true
panel.hidesOnDeactivate = false
panel.animationBehavior = .none
panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
let glass = NSGlassEffectView()
panel.contentView = glass

func run(_ command: Command) {
  switch command.cmd {
  case "place":
    guard let x = command.x, let y = command.y, let w = command.w, let h = command.h, let radius = command.radius
    else { fail("place needs x, y, w, h and radius") }
    guard let primary = NSScreen.screens.first else { return }
    // Under a panel already up it stays seen.
    if !panel.isVisible { panel.alphaValue = 0 }
    glass.cornerRadius = radius
    panel.setFrame(NSRect(x: x, y: primary.frame.height - y - h, width: w, height: h), display: true)
    panel.orderFrontRegardless()
  case "show":
    panel.alphaValue = 1
  case "hide":
    panel.orderOut(nil)
  default:
    fail("unknown command \(command.cmd)")
  }
}

Thread.detachNewThread {
  while let line = readLine() {
    do {
      let command = try JSONDecoder().decode(Command.self, from: Data(line.utf8))
      DispatchQueue.main.async { run(command) }
    } catch {
      fail("cannot read \(line): \(error)")
    }
  }
  exit(0)
}
app.run()
