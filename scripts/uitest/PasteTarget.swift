import AppKit
let out = CommandLine.arguments.dropFirst().first ?? "/dev/null"
final class D: NSObject, NSApplicationDelegate, NSTextViewDelegate {
    var w: NSWindow!
    var tv: NSTextView!
    func applicationDidFinishLaunching(_ n: Notification) {
        w = NSWindow(contentRect: NSRect(x: 120, y: 160, width: 460, height: 280), styleMask: [.titled], backing: .buffered, defer: false)
        w.title = "Qlip test hedefi (otomatik kapanir)"
        let sv = NSTextView.scrollableTextView()
        tv = sv.documentView as? NSTextView
        tv.isRichText = true
        tv.importsGraphics = true
        tv.delegate = self
        sv.frame = w.contentView!.bounds
        sv.autoresizingMask = [.width, .height]
        w.contentView!.addSubview(sv)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(tv)
        NSApp.activate(ignoringOtherApps: true)
        dump()
    }
    func textDidChange(_ n: Notification) { dump() }
    func dump() {
        let s = tv.attributedString()
        var attach = 0, bold = 0
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { attrs, range, _ in
            if attrs[.attachment] != nil { attach += 1 }
            if let f = attrs[.font] as? NSFont, f.fontDescriptor.symbolicTraits.contains(.bold) { bold += range.length }
        }
        try? "ATTACH=\(attach)\nBOLD=\(bold)\n\(s.string)".write(toFile: out, atomically: true, encoding: .utf8)
    }
}
let main = NSMenu()
let appItem = NSMenuItem(); appItem.submenu = NSMenu(); main.addItem(appItem)
let editItem = NSMenuItem(); let edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
editItem.submenu = edit; main.addItem(editItem)
NSApplication.shared.mainMenu = main
let d = D()
NSApplication.shared.delegate = d
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
