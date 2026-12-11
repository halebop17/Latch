import AppKit
import SwiftUI

/// A simple NSWindowController that hosts SettingsView.
/// Bypasses SwiftUI's Settings scene internals, which are unreliable
/// for .accessory activation-policy (menu-bar-only) apps.
/// The tabs are a native preferences-style toolbar; SettingsView shows the selected one.
final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {

    static let shared = SettingsWindowController()

    private init() {
        let hosting = NSHostingController(rootView: SettingsView())
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable]
        super.init(window: window)
        window.delegate = self
        let toolbar = NSToolbar(identifier: "LatchSettingsToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .preference
        window.setFrameAutosaveName("LatchSettingsFrame")
        window.center()
        select(UserDefaults.standard.string(forKey: SettingsView.selectedTabKey) ?? "general")
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Opens Settings, optionally switching to a given tab (a SettingsView.Tab id).
    func show(tab: String? = nil) {
        if let tab { select(tab) }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible == true {
            window?.makeKeyAndOrderFront(nil)
        } else {
            showWindow(nil)
        }
    }

    /// Selects a tab: SettingsView follows the stored value; the toolbar and title follow here.
    private func select(_ id: String) {
        let tab = SettingsView.tabs.first { $0.id == id } ?? SettingsView.tabs[0]
        UserDefaults.standard.set(tab.id, forKey: SettingsView.selectedTabKey)
        window?.toolbar?.selectedItemIdentifier = NSToolbarItem.Identifier(tab.id)
        window?.title = tab.title
    }

    @objc private func toolbarItemClicked(_ item: NSToolbarItem) {
        select(item.itemIdentifier.rawValue)
    }

    // MARK: - NSToolbarDelegate

    private var tabIdentifiers: [NSToolbarItem.Identifier] {
        SettingsView.tabs.map { NSToolbarItem.Identifier($0.id) }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { tabIdentifiers }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { tabIdentifiers }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { tabIdentifiers }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let tab = SettingsView.tabs.first(where: { $0.id == itemIdentifier.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.title
        item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
        item.target = self
        item.action = #selector(toolbarItemClicked(_:))
        return item
    }

    // Keep window level sensible when app is a background accessory
    func windowDidBecomeKey(_ notification: Notification) {
        window?.level = .floating
    }

    func windowDidResignKey(_ notification: Notification) {
        window?.level = .normal
    }
}
