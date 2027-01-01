//  AppDelegate+ToolWindows.swift
//  C64 IDE
//
//  Handles opening and managing tool windows, file operations, BASIC dialect management,
//  and application UI actions.

import Cocoa
import SwiftUI

// MARK: - Tool Windows

@MainActor
extension AppDelegate {

    /// Lazily creates a tool window controller on first use, then shows and focuses it.
    private func show<T: NSWindowController>(_ controller: inout T?, make: () -> T) {
        if controller == nil { controller = make() }
        controller?.window?.makeKeyAndOrderFront(nil)
    }

    /// Opens or focuses the Sprite Editor window.
    @objc func openSpriteEditor(_ sender: Any?) {
        show(&spriteEditorController) { SpriteEditorWindowController() }
    }

    /// Opens or focuses the Character Set Editor window.
    @objc func openCharEditor(_ sender: Any?) {
        show(&charEditorController) { CharEditorWindowController() }
    }

    /// Opens or focuses the Source Debugger window.
    @objc func openDebugger(_ sender: Any?) {
        if debuggerController == nil {
            debuggerController = DebuggerWindowController()
            if let debuggerVC = debuggerController?.window?.contentViewController as? DebuggerViewController {
                // Bind the editor line highlight callback once during initialization.
                debuggerVC.onDebugLineChanged = { [weak self] line in
                    if let line = line {
                        self?.mainWindowController?.highlightDebugLine(line)
                    } else {
                        self?.mainWindowController?.clearDebugHighlight()
                    }
                }
            }
        }

        // Refresh debug info whenever the debugger window opens to ensure
        // PC→line mapping matches the most recent build output.
        if let debuggerVC = debuggerController?.debuggerVC {
            debuggerVC.debugInfo = mainWindowController?.buildManager.lastDebugInfo

            // Attach to a live emulator session if one is already running.
            if debuggerVC.debugTarget == nil,
               let live = EmulatorCoordinator.shared.debuggable {
                debuggerVC.debugTarget = live
            }
        }

        debuggerController?.window?.makeKeyAndOrderFront(nil)
    }

    /// Opens or focuses the 6502 Disassembler window.
    @objc func openDisassembler(_ sender: Any?) {
        show(&disassemblerController) { DisassemblerWindowController() }
    }

    /// Opens the disassembler and loads a specific file (used by the D64 browser).
    func openDisassemblerWith(url: URL) {
        openDisassembler(nil)
        if let vc = disassemblerController?.window?.contentViewController as? DisassemblerViewController {
            vc.loadFile(url)
        }
    }

    /// Opens the disassembler on the machine code stored behind a BASIC
    /// program -- the `10 SYS2061` loader case, where the file is really a
    /// machine language program with a one-line stub in front of it.
    ///
    /// The listing starts at the first byte after the program's last line and
    /// labels the stub's `SYS` target, so the entry point is easy to find even
    /// when alignment padding sits in front of it.
    func openDisassembler(machineCodeFollowing layout: BasicPrgLayout, in prg: Data, name: String) {
        openDisassembler(nil)
        guard let vc = disassemblerController?.window?.contentViewController as? DisassemblerViewController else { return }
        let code = Array(layout.machineCode(in: prg).prefix(Disassembler6502.addressSpaceSize))
        vc.loadMachineCode(code, at: layout.trailingAddress,
                           entryPoint: layout.sysTargetsTrailingBytes ? layout.sysAddress : nil,
                           source: "\(name) (machine code after BASIC)",
                           baseName: (name as NSString).deletingPathExtension)
    }

    /// Opens or focuses the D64 Disk Image Browser window.
    @objc func openD64Browser(_ sender: Any?) {
        show(&diskBrowserController) { D64BrowserWindowController() }
    }

    /// Opens or focuses the TAP Tape Image Browser window.
    @objc func openTAPBrowser(_ sender: Any?) {
        show(&tapBrowserController) { TAPBrowserWindowController() }
    }

    /// Opens or focuses the SID Sound Chip Editor window.
    @objc func openSIDEditor(_ sender: Any?) {
        show(&sidEditorController) { SIDEditorWindowController() }
    }

    /// Opens or focuses the Graphics Editor window.
    @objc func openGfxEditor(_ sender: Any?) {
        show(&gfxEditorController) { GfxEditorWindowController() }
    }

    /// Opens the Graphics Editor on an image produced elsewhere — currently the
    /// Image Converter's "→ Editor" button. `imageData` is in Koala or Art
    /// Studio layout, matching `multiColor`.
    ///
    /// Returns false if the editor holds unsaved work and the user declined to
    /// replace it.
    @discardableResult
    func openGfxEditorWith(imageData: Data, multiColor: Bool) -> Bool {
        if gfxEditorController?.isModified == true {
            let alert = NSAlert()
            alert.messageText = "Replace the image in the Graphics Editor?"
            alert.informativeText = "The Graphics Editor has unsaved changes. Loading the converted image will discard them."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
        }

        openGfxEditor(nil)
        guard let editor = gfxEditorController?.window?.contentViewController as? GfxEditorViewController else {
            return false
        }
        return editor.loadConvertedImage(imageData, multiColor: multiColor)
    }

    /// Opens or focuses the Number Base Converter window.
    @objc func openNumberConverter(_ sender: Any?) {
        show(&numberConverterController) { NumberConverterWindowController() }
    }

    /// Opens or focuses the PETSCII Character Map window.
    @objc func openPETSCIIMap(_ sender: Any?) {
        show(&petsciiMapController) { PETSCIIMapWindowController() }
    }

    /// Opens or focuses the Image Format Converter window.
    @objc func openImageConverter(_ sender: Any?) {
        show(&imageConverterController) { ImageConverterWindowController() }
    }

    /// Opens or focuses the ROM Character Set Viewer window.
    @objc func openCharROMViewer(_ sender: Any?) {
        show(&charROMViewerController) { CharROMViewerWindowController() }
    }

    /// Opens or focuses the Tile Map Editor window.
    @objc func openMapEditor(_ sender: Any?) {
        show(&mapEditorController) { MapEditorWindowController() }
    }

    /// Opens or focuses the Memory Map Viewer window.
    @objc func openMemoryMap(_ sender: Any?) {
        show(&memoryMapController) { MemoryMapWindowController() }
    }

    /// Opens or focuses the user manual (Help → C64 IDE Help).
    @objc func showManual(_ sender: Any?) {
        show(&manualController) { ManualWindowController() }
    }
}

// MARK: - File & Editor Actions

@MainActor
extension AppDelegate {

    /// Creates a new untitled BASIC file in a new tab or window.
    @objc func newBasicFile(_ sender: Any?) {
        if let wc = mainWindowController {
            wc.addNewTab(with: C64Document(fileType: .basic, content: ""))
        } else {
            openNewWindow()
        }
    }

    /// Creates a new assembly file with a standard BASIC stub and load address.
    @objc func newAssemblyFile(_ sender: Any?) {
        guard let wc = mainWindowController else { openNewWindow(); return }

        let dialect      = BasicDialectManager.shared.activeDialect
        let loadAddr     = dialect?.loadAddress ?? 0x0801
        let needsStub    = dialect?.requiresSYSStub ?? true

        // Stub bytes ahead of the SYS target: next-line link (2) + line number (2)
        // + SYS token (1) + ASCII digits of the target address + terminating 0 (1)
        // + end-of-program link (2) = 8 + digit count. The digit count depends on
        // the address itself (a 5-digit SYS needs a 13-byte stub, i.e. any load
        // address of $270C or above), so iterate to a fixed point.
        let sysAddr: Int
        if let explicit = dialect?.activationSYS {
            sysAddr = Int(explicit)
        } else {
            let base = Int(loadAddr) + 8
            var addr = base + 4
            while addr != base + String(addr).count {
                addr = base + String(addr).count
            }
            sysAddr = addr
        }

        let loadAddrHex  = String(format: "$%04X", loadAddr)
        let sysAddrStr   = String(sysAddr)
        let dialectNote  = dialect.map { "; dialect: \($0.name)" }
                           ?? "; dialect: Standard BASIC V2"

        var lines: [String] = [
            "; ── New Assembly Program ──",
            dialectNote,
            "",
            ".export __LOADADDR__: absolute = 1",
            "",
            ".segment \"LOADADDR\"",
            "    .word \(loadAddrHex)",
            "",
        ]

        if needsStub {
            let lineNum = 10
            lines += [
                ".segment \"STARTUP\"",
                "    ; BASIC stub: \(lineNum) SYS \(sysAddrStr)",
                "    .word @end",
                "    .word \(lineNum)",
                "    .byte $9E",
                "    .byte \"\(sysAddrStr)\",0",
                "@end:",
                "    .word 0",
                "",
            ]
        }

        lines += [
            ".segment \"CODE\"",
            "",
            "_start:",
            "    ; Your code here",
            "",
            "    rts",
        ]

        wc.addNewTab(with: C64Document(fileType: .assembly, content: lines.joined(separator: "\n")))
    }

    /// Closes the active editor tab -- but only if the main editor window is
    /// actually the key window. This is nil-targeted from the menu (see
    /// AppDelegate+Menu.swift), so when some other window is frontmost (About
    /// panel, a tool window, Preferences, etc.) and doesn't itself implement
    /// closeTab(_:), the responder chain search falls all the way up to
    /// NSApp.delegate -- this method -- which would otherwise close a tab in
    /// a window the user isn't even looking at. Falling back to performClose
    /// on the key window makes Cmd-W do the expected thing everywhere.
    @objc func closeTab(_ sender: Any?) {
        guard let keyWindow = NSApp.keyWindow else { return }
        guard mainWindowController?.window === keyWindow else {
            keyWindow.performClose(sender)
            return
        }
        mainWindowController?.closeActiveTab()
    }

    /// Opens a file picker for BASIC, assembly, or PRG files.
    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .init(filenameExtension: "bas")!,
            .init(filenameExtension: "asm")!,
            .init(filenameExtension: "s")!,
            .init(filenameExtension: "prg")!,
            .init(filenameExtension: "vis")!,
            .init(filenameExtension: "txt")!,
        ]
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            if response == .OK, let url = panel.url {
                self?.mainWindowController?.loadDocument(from: url)
            }
        }
    }
}

// MARK: - BASIC Dialect & Plugins

@MainActor
extension AppDelegate {

    /// Switches the active BASIC dialect and updates syntax highlighting.
    @objc func selectDialect(_ sender: NSMenuItem) {
        let manager = BasicDialectManager.shared
        if sender.tag == -1 {
            manager.setActiveDialect(nil as BasicDialect?)
        } else if sender.tag < manager.availableDialects.count {
            manager.setActiveDialect(manager.availableDialects[sender.tag])
        }

        let name = manager.activeDialect?.name ?? "Standard BASIC V2"
        mainWindowController?.bottomPanelController.appendBuildOutput(
            "BASIC dialect: \(name) (\(manager.allKeywordNames.count) keywords)", type: .info)
    }

    /// Ticks the active dialect in the BASIC Dialect menu. The dialect can
    /// change without the menu being used, so this reads it from the manager.
    func updateDialectMenuState() {
        let manager = BasicDialectManager.shared
        let activeName = manager.activeDialect?.name
        var menus = [NSApp.mainMenu].compactMap { $0 }
        while let menu = menus.popLast() {
            for item in menu.items {
                if let submenu = item.submenu { menus.append(submenu) }
                guard item.action == #selector(selectDialect(_:)) else { continue }
                let name = manager.availableDialects.indices.contains(item.tag)
                    ? manager.availableDialects[item.tag].name : nil
                item.state = name == activeName ? .on : .off
            }
        }
    }

    /// Opens the plugin directory in Finder.
    @objc func openPluginsFolder(_ sender: Any?) {
        let dir = BasicDialectManager.pluginDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    /// Opens the Plugin Editor for the currently active dialect.
    @objc func openPluginEditor(_ sender: Any?) {
        if pluginEditorController == nil { pluginEditorController = PluginEditorWindowController() }

        if let activeDialect = BasicDialectManager.shared.activeDialect {
            let safeName = activeDialect.name.replacingOccurrences(of: " ", with: "_")
            let possibleURLs = [
                BasicDialectManager.pluginDirectory.appendingPathComponent("\(safeName).c64basic"),
                Bundle.main.resourceURL?.appendingPathComponent("\(safeName).c64basic"),
                Bundle.main.resourceURL?.appendingPathComponent("Plugins/\(safeName).c64basic"),
            ].compactMap { $0 }
            let sourceURL = possibleURLs.first { FileManager.default.fileExists(atPath: $0.path) }
            pluginEditorController?.loadDialect(activeDialect, from: sourceURL)
        }

        pluginEditorController?.window?.makeKeyAndOrderFront(nil)
    }

    /// Prompts the user to install a `.c64basic` plugin file.
    @objc func installPlugin(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "c64basic")!]
        panel.title = "Install BASIC Dialect Plugin"
        panel.message = "Select a .c64basic plugin file to install"

        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }

            guard let dialect = BasicDialectManager.shared.loadPlugin(from: url) else {
                let alert = NSAlert()
                alert.messageText = "Invalid Plugin"
                alert.informativeText = "The file could not be parsed as a valid .c64basic plugin."
                alert.alertStyle = .warning
                alert.runModal()
                return
            }

            let destDir = BasicDialectManager.pluginDirectory
            try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
            let destURL = destDir.appendingPathComponent(url.lastPathComponent)

            if FileManager.default.fileExists(atPath: destURL.path) {
                let existing = BasicDialectManager.shared.loadPlugin(from: destURL)
                let existingVer = existing?.version ?? "unknown"
                let newVer = dialect.version ?? "unknown"

                let alert = NSAlert()
                alert.messageText = "Plugin Already Installed"
                alert.informativeText = "\"\(dialect.name)\" is already installed (v\(existingVer)). Replace with v\(newVer)?"
                alert.addButton(withTitle: "Replace")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                try? FileManager.default.removeItem(at: destURL)
            }

            do {
                try FileManager.default.copyItem(at: url, to: destURL)
                BasicDialectManager.shared.addDialect(dialect)

                self?.mainWindowController?.bottomPanelController.appendBuildOutput(
                    "✓ Installed plugin: \(dialect.name) (\(dialect.keywords.count) keywords)", type: .success)

                let alert = NSAlert()
                alert.messageText = "Plugin Installed"
                alert.informativeText = "\"\(dialect.name)\" has been installed with \(dialect.keywords.count) keywords. Select it from Tools → BASIC Dialect."
                alert.runModal()
            } catch {
                let alert = NSAlert()
                alert.messageText = "Installation Failed"
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
                alert.runModal()
            }
        }
    }

    /// Opens the BASIC line renumbering dialog.
    @objc func renumberLines(_ sender: Any?) {
        mainWindowController?.editorViewController.performRenumber()
    }
}

// MARK: - View Actions

extension AppDelegate: NSMenuItemValidation {
    /// Validates menu items dynamically. Extend this method to add more validation rules.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(showProjectSettings(_:)),
             #selector(saveProject(_:)),
             #selector(closeProject(_:)):
            return ProjectManager.shared.isProjectOpen
        case #selector(renumberLines(_:)),
             #selector(compileBASIC(_:)):
            // Only meaningful for a BASIC document in the active tab.
            return mainWindowController?.editorViewController.document
                .fileType.usesBasicHighlighting == true
        case #selector(toggleSyntaxCheck(_:)):
            menuItem.state = EditorViewController.syntaxCheckEnabled ? .on : .off
            return true
        case #selector(toggleCodeCompletion(_:)):
            menuItem.state = EditorViewController.codeCompletionEnabled ? .on : .off
            return true
        case #selector(toggleHoverTooltips(_:)):
            menuItem.state = TooltipProvider.hoverTooltipsEnabled ? .on : .off
            return true
        default:
            return true
        }
    }
}

@MainActor
extension AppDelegate {

    /// Toggles the right-side reference panel.
    @objc func toggleReference(_ sender: Any?) {
        mainWindowController?.toggleRightPanel(sender)
    }

    /// Toggles the bottom console panel.
    @objc func toggleConsole(_ sender: Any?) {
        mainWindowController?.toggleBottomPanel(sender)
    }

    /// Turns the live syntax checker on or off. Open editors observe the
    /// setting and re-check (or clear their marks) on their own.
    @objc func toggleSyntaxCheck(_ sender: Any?) {
        EditorViewController.syntaxCheckEnabled.toggle()
    }

    /// Turns the offline code completion popup on or off. The setting is
    /// read on every keystroke, so open editors follow it at once.
    @objc func toggleCodeCompletion(_ sender: Any?) {
        EditorViewController.codeCompletionEnabled.toggle()
    }

    /// Turns the editor's hover tooltips (keyword help and syntax-check
    /// messages) on or off. Each mouse move reads the setting, so open
    /// editors follow it at once.
    @objc func toggleHoverTooltips(_ sender: Any?) {
        TooltipProvider.hoverTooltipsEnabled.toggle()
    }

    /// Opens the build and emulator preferences sheet.
    @objc func showPreferences(_ sender: Any?) {
        mainWindowController?.showBuildPreferences(sender)
    }

    /// Opens the active project settings sheet.
    @objc func showProjectSettings(_ sender: Any?) {
        mainWindowController?.showProjectSettings(sender)
    }

    /// Opens a SwiftUI-based font preferences sheet.
    @objc func showFontPreferences(_ sender: Any?) {
        let viewModel = EditorFontPreferencesViewModel()
        let hostingController = NSHostingController(rootView:
            EditorFontPreferencesView(viewModel: viewModel, onDismiss: { [weak self] in
                guard let self = self, let sheet = self.mainWindowController?.window?.attachedSheet else { return }
                self.mainWindowController?.window?.endSheet(sheet)
            })
        )
        let prefsWindow = NSWindow(contentViewController: hostingController)
        prefsWindow.title = "Editor Font"
        prefsWindow.styleMask = [.titled, .closable]
        prefsWindow.center()
        mainWindowController?.window?.beginSheet(prefsWindow) { _ in }
    }

    @objc func increaseFontSize(_ sender: Any?) { EditorFontManager.shared.increaseFontSize() }
    @objc func decreaseFontSize(_ sender: Any?) { EditorFontManager.shared.decreaseFontSize() }
    @objc func resetFontSize(_ sender: Any?)    { EditorFontManager.shared.resetToDefaults() }
}

// MARK: - About Panel

@MainActor
extension AppDelegate {

    /// Displays the custom About panel with version info, website, and contact links.
    @objc func showAboutPanel(_ sender: Any?) {
        if let panel = aboutPanel {
            panel.makeKeyAndOrderFront(nil)
            return
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 260),
            styleMask: NSWindow.StyleMask([.titled, .closable]),
            backing: .buffered,
            defer: false
        )
        panel.title = "About C64 IDE"
        panel.isReleasedWhenClosed = false
        panel.center()

        let container = NSView(frame: panel.contentView!.bounds)
        container.autoresizingMask = [.width, .height]
        panel.contentView?.addSubview(container)

        let iconView = NSImageView(frame: NSRect(x: 150, y: 180, width: 80, height: 80))
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        container.addSubview(iconView)

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build   = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""

        let nameLabel = NSTextField(labelWithString: "C64 IDE")
        nameLabel.font = NSFont.boldSystemFont(ofSize: 16)
        nameLabel.alignment = .center
        nameLabel.frame = NSRect(x: 40, y: 148, width: 300, height: 22)
        container.addSubview(nameLabel)

        let versionLabel = NSTextField(labelWithString: "Version \(version) (\(build))")
        versionLabel.font = NSFont.systemFont(ofSize: 12)
        versionLabel.textColor = .secondaryLabelColor
        versionLabel.alignment = .center
        versionLabel.frame = NSRect(x: 40, y: 124, width: 300, height: 18)
        container.addSubview(versionLabel)

        let copyrightLabel = NSTextField(labelWithString: "© \(Calendar.current.component(.year, from: Date())) Gopher Broke Software")
        copyrightLabel.font = NSFont.systemFont(ofSize: 11)
        copyrightLabel.textColor = .secondaryLabelColor
        copyrightLabel.alignment = .center
        copyrightLabel.frame = NSRect(x: 40, y: 102, width: 300, height: 16)
        container.addSubview(copyrightLabel)

        let websiteButton = NSButton(frame: NSRect(x: 90, y: 64, width: 200, height: 24))
        websiteButton.title = "gopherbrokesoftware.com"
        websiteButton.bezelStyle = .inline
        websiteButton.isBordered = false
        websiteButton.contentTintColor = NSColor.linkColor
        websiteButton.font = NSFont.systemFont(ofSize: 13)
        websiteButton.target = self
        websiteButton.action = #selector(openWebsite(_:))
        container.addSubview(websiteButton)

        let contactButton = NSButton(frame: NSRect(x: 40, y: 36, width: 300, height: 24))
        contactButton.title = "Contact Developer (dnsgeek@duck.com)"
        contactButton.bezelStyle = .inline
        contactButton.isBordered = false
        contactButton.contentTintColor = NSColor.linkColor
        contactButton.font = NSFont.systemFont(ofSize: 12)
        contactButton.target = self
        contactButton.action = #selector(contactDeveloper(_:))
        container.addSubview(contactButton)

        self.aboutPanel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    @objc func openWebsite(_ sender: Any?) {
        if let url = URL(string: "https://gopherbrokesoftware.com/") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func contactDeveloper(_ sender: Any?) {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
        let subject = "C64 IDE Feedback - v.\(version)"
        let encoded = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? subject
        if let url = URL(string: "mailto:dnsgeek@duck.com?subject=\(encoded)") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func checkForUpdates(_ sender: Any?) {
        UpdateChecker.shared.checkForUpdates(silently: false)
    }
}

