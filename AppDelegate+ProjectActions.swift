//  AppDelegate+ProjectActions.swift
//  C64 IDE
//
//  Project management, session persistence, and recent files handling.

import Cocoa

extension AppDelegate {

    // MARK: - Project Notifications

    /// Updates the main window when a project is opened.
    @MainActor @objc func handleProjectDidOpen(_ notification: Notification) {
        guard let wc = mainWindowController else { return }
        let pm = ProjectManager.shared
        guard let project = pm.activeProject, let root = pm.projectRoot else { return }

        wc.window?.title = "\(project.name) — C64 IDE"
        wc.closeAllTabs()

        var restoredCount = 0
        for relativePath in project.session.openFiles {
            let url = ProjectSession.absoluteURL(for: relativePath, root: root)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            wc.loadDocument(from: url)
            restoredCount += 1
        }

        if restoredCount > 0 {
            let idx = project.session.selectedTab
            if let tabView = wc.editorTabView, idx >= 0, idx < tabView.numberOfTabViewItems {
                tabView.selectTabViewItem(at: idx)
            }
        }

        for (relativePath, lines) in project.session.breakpoints {
            let url = ProjectSession.absoluteURL(for: relativePath, root: root)
            wc.restoreBreakpoints(lines, forFileURL: url)
        }

        pm.applyBuildOptions(to: wc.buildConfig)
        rebuildRecentProjectsMenu()
        wc.refreshGitStatus()
        wc.buildManager.project     = ProjectManager.shared.activeProject
        wc.buildManager.projectRoot = ProjectManager.shared.projectRoot
        wc.refreshDiskHint()

        // Persist last open project for auto-reopen on next launch
        if let url = ProjectManager.shared.projectURL {
            UserDefaults.standard.set(url.path, forKey: "lastProjectURL")
        }
    }

    /// Cleans up UI state when a project is closed.
    @MainActor @objc func handleProjectDidClose(_ notification: Notification) {
        // Close the project's tabs; otherwise a subsequent restoreSession() would
        // merge the previous non-project tabs into the still-open project tabs.
        mainWindowController?.closeAllTabs()
        mainWindowController?.window?.title = "C64 IDE"
        mainWindowController?.clearGitStatus()
        rebuildRecentProjectsMenu()
        mainWindowController?.buildConfig.removeProject()
        mainWindowController?.buildManager.project     = nil
        mainWindowController?.buildManager.projectRoot = nil
        mainWindowController?.refreshDiskHint()
        UserDefaults.standard.removeObject(forKey: "lastProjectURL")
    }

    /// Updates the window title to show unsaved changes indicator.
    @MainActor @objc func handleProjectDirtyChanged(_ notification: Notification) {
        updateWindowTitleDirtyIndicator()
    }

    @MainActor private func updateWindowTitleDirtyIndicator() {
        guard let wc = mainWindowController,
              let project = ProjectManager.shared.activeProject else { return }
        let dot = ProjectManager.shared.isDirty ? " •" : ""
        wc.window?.title = "\(project.name)\(dot) — C64 IDE"
    }

    /// Opens the map editor when triggered by a charset notification, then
    /// hands it the charset directly.
    ///
    /// The direct hand-off is required, not just belt-and-braces: opening the
    /// window creates the Map Editor's own observer *while this notification
    /// is being delivered*, and NotificationCenter does not deliver an
    /// in-flight notification to an observer registered during its dispatch.
    /// Relying on the observer alone made the first "Send to Map Editor"
    /// click do nothing.
    @MainActor @objc func handleCharsetSendToMapEditor(_ notification: Notification) {
        let wasOpen = mapEditorController != nil
        openMapEditor(nil)
        guard !wasOpen, let payload = CharsetPayload(notification: notification) else { return }
        mapEditorController?.applyCharset(payload)
    }
}

// MARK: - Project Actions

extension AppDelegate {

    /// Prompts the user to create a new project directory.
    @MainActor @objc func newProject(_ sender: Any?) {
        let nameAlert = NSAlert()
        nameAlert.messageText = "New Project"
        nameAlert.informativeText = "Enter a name for your new project."
        nameAlert.addButton(withTitle: "Create")
        nameAlert.addButton(withTitle: "Cancel")

        let nameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        nameField.placeholderString = "MyGame"
        nameAlert.accessoryView = nameField
        nameAlert.window.initialFirstResponder = nameField

        guard nameAlert.runModal() == .alertFirstButtonReturn else { return }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.title = "Choose Project Location"
        panel.message = "Choose a folder for \"\(name)\""
        panel.prompt = "Create"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let location = panel.url else { return }
        let projectDir = location.appendingPathComponent(name)
        ProjectManager.shared.createProject(name: name, at: projectDir)
    }

    /// Opens an existing `.c64proj` file.
    @MainActor @objc func openProjectDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "Open Project"
        panel.allowedContentTypes = [.init(filenameExtension: C64Project.fileExtension)!]
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        ProjectManager.shared.openProject(at: url)
    }

    /// Opens a project from the recent projects list.
    @MainActor @objc func openRecentProject(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        ProjectManager.shared.openProject(at: URL(fileURLWithPath: path))
    }

    /// The files open in the editor, which of them is selected, and their
    /// breakpoints. Untitled tabs have no file to reopen, so they are left out
    /// of the list and of the selected index.
    @MainActor func currentEditorSession() -> (files: [URL], selectedTab: Int, breakpoints: [URL: [Int]])? {
        guard let wc = mainWindowController else { return nil }
        let editors = wc.allEditors.filter { $0.document.fileURL != nil }
        let current: EditorViewController? = wc.editorViewController

        // uniquingKeysWith merges duplicates: if the same file is open in two
        // tabs, uniqueKeysWithValues would trap at runtime.
        let breakpoints = Dictionary(
            editors.compactMap { editor -> (URL, [Int])? in
                guard let url = editor.document.fileURL else { return nil }
                let lines = Array(editor.breakpointLines).sorted()
                return lines.isEmpty ? nil : (url, lines)
            },
            uniquingKeysWith: { Array(Set($0 + $1)).sorted() }
        )
        return (files: editors.compactMap { $0.document.fileURL },
                selectedTab: editors.firstIndex { $0 === current } ?? 0,
                breakpoints: breakpoints)
    }

    /// Writes the open tabs to the project file, so the project reopens the
    /// way it was left. Call before the project's tabs are closed.
    @MainActor func saveProjectSession() {
        guard ProjectManager.shared.isProjectOpen, let session = currentEditorSession() else { return }
        ProjectManager.shared.saveSession(
            openFilePaths: session.files,
            selectedTab: session.selectedTab,
            breakpoints: session.breakpoints
        )
    }

    /// Saves the current project state and captures the active session.
    @MainActor @objc func saveProject(_ sender: Any?) {
        guard ProjectManager.shared.isProjectOpen else { return }
        if let session = currentEditorSession() {
            ProjectManager.shared.captureSession(
                openFilePaths: session.files,
                selectedTab: session.selectedTab,
                breakpoints: session.breakpoints
            )
        }
        do {
            try ProjectManager.shared.saveProject()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not save project"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .critical
            alert.runModal()
        }
    }

    /// Closes the active project with unsaved change prompts.
    @MainActor @objc func closeProject(_ sender: Any?) {
        let pm = ProjectManager.shared
        guard pm.isProjectOpen else { return }
        if pm.isDirty {
            switch pm.promptSave(projectName: pm.activeProject?.name ?? "project") {
            case .save:
                guard (try? pm.saveProject()) != nil else { return }
            case .discard:
                break
            case .cancel:
                return
            }
        }
        // handleProjectDidClose calls closeAllTabs(), which discards editor
        // contents without prompting, so ask about unsaved documents first.
        guard promptToSaveDirtyEditors() else { return }
        saveProjectSession()
        pm.closeProject()
        restoreSession()
    }

    /// Saves the current document. This leaves the project unmodified: its
    /// file records which tabs are open, and that is saved when it closes.
    @MainActor @objc func saveCurrentDocument(_ sender: Any?) {
        mainWindowController?.saveDocument(sender)
    }

    // MARK: - Recent Projects Menu

    /// Rebuilds the recent projects submenu with current entries.
    @MainActor func rebuildRecentProjectsMenu() {
        guard let recentMenu = recentProjectsMenu else { return }

        recentMenu.removeAllItems()
        let recents = ProjectManager.shared.recentProjects

        if recents.isEmpty {
            let empty = NSMenuItem(title: "No Recent Projects", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recentMenu.addItem(empty)
        } else {
            for url in recents {
                let item = NSMenuItem(
                    title: url.deletingPathExtension().lastPathComponent,
                    action: #selector(openRecentProject(_:)),
                    keyEquivalent: ""
                )
                item.representedObject = url.path
                item.toolTip = url.path
                recentMenu.addItem(item)
            }
            recentMenu.addItem(.separator())
            recentMenu.addItem(NSMenuItem(
                title: "Clear Recent Projects",
                action: #selector(clearRecentProjects(_:)),
                keyEquivalent: ""
            ))
        }
    }

    /// Clears the recent projects list from user defaults.
    @MainActor @objc func clearRecentProjects(_ sender: Any?) {
        ProjectManager.shared.clearRecentProjects()
        rebuildRecentProjectsMenu()
    }
}

