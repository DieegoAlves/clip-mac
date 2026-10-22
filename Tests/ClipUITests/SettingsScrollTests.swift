import AppKit
import Testing
@testable import ClipUI

@MainActor
@Suite struct SettingsScrollTests {
    @Test func settingsScrollWhenWindowIsShort() throws {
        let c = SettingsWindowController(hooks: .init(settingsChanged: {}, applyShortcut: { _ in true },
            isPaused: { false }, setPaused: { _ in }, eraseHistory: {}, itemCount: { 3 }))
        let scroll = try #require(c.buildContent() as? NSScrollView)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 320),
                           styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.contentView = scroll
        scroll.layoutSubtreeIfNeeded()
        let doc = try #require(scroll.documentView)
        #expect(doc.isFlipped)
        #expect(doc.frame.height > scroll.contentView.bounds.height + 100)
        // topo visível no início; rola até o fim e o botão de apagar fica alcançável
        #expect(scroll.contentView.bounds.origin.y == 0)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: doc.frame.height - scroll.contentView.bounds.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        #expect(scroll.contentView.bounds.maxY == doc.frame.height)
        if let dir = ProcessInfo.processInfo.environment["CLIP_EVIDENCE_DIR"],
           let rep = scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds) {
            scroll.cacheDisplay(in: scroll.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/settings-scrolled-bottom.png"))
            print("doc=\(doc.frame.size) visible=\(scroll.contentView.bounds.size)")
        }
    }
}
