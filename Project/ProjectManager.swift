import Foundation
import AppKit

// MARK: - Notifications

extension Notification.Name {
    /// Posted on the main thread after a project opens successfully.
    /// `object` = `ProjectManager`, `userInfo["projectURL"]` = URL
    static let projectDidOpen  = Notification.Name("C64IDE.projectDidOpen")

    /// Posted on the main thread after a project closes.
    /// `object` = `ProjectManager`
    static let projectDidClose = Notification.Name("C64IDE.projectDidClose")

    /// Posted whenever the project's dirty state changes.
    /// `object` = `ProjectManager`
    static let projectDirtyStateChanged = Notification.Name("C64IDE.projectDirtyStateChanged")
}

// MARK: - ProjectManager

@MainActor
final class ProjectManager {

    // MARK: - Singleton

    static let shared = ProjectManager()
    private init() {
        loadRecentProjects()
    }

    // MARK: - State

    /// The currently open project, or `nil` in loose-file mode.
    private(set) var activeProject: C64Project?

    /// URL of the `.c64proj` file on disk.
    private(set) var projectURL: URL?

    /// Root directory of the project (parent of the `.c64proj` file).
    var projectRoot: URL? { projectURL?.deletingLastPathComponent() }

    /// True when the project has changes not yet written to disk.
    private(set) var isDirty: Bool = false {
        didSet {
            guard isDirty != oldValue else { return }
            NotificationCenter.default.post(name: .projectDirtyStateChanged, object: self)
        }
    }

    /// Whether a project is currently open.
    var isProjectOpen: Bool { activeProject != nil }

    // MARK: - Recent Projects

    private let recentProjectsKey = "recentProjects"
    private let maxRecentProjects = 10

    /// Most-recently-used project URLs (most recent first).
    private(set) var recentProjects: [URL] = []

    private func loadRecentProjects() {
        let paths = UserDefaults.standard.stringArray(forKey: recentProjectsKey) ?? []
        recentProjects = paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func addToRecents(_ url: URL) {
        recentProjects.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        recentProjects.insert(url, at: 0)
        if recentProjects.count > maxRecentProjects {
            recentProjects = Array(recentProjects.prefix(maxRecentProjects))
        }
        UserDefaults.standard.set(recentProjects.map { $0.path }, forKey: recentProjectsKey)
        // The caller posts .projectDidOpen, whose handler rebuilds the
        // Recent Projects submenu; posting it here too ran that handler twice.
    }

    func clearRecentProjects() {
        recentProjects = []
        UserDefaults.standard.removeObject(forKey: recentProjectsKey)
    }

    // MARK: - Open

    /// Opens a `.c64proj` file. Prompts to save the current project first if dirty.
    /// - Returns: `true` if the project was successfully opened.
    @discardableResult
    func openProject(at url: URL) -> Bool {
        guard url.pathExtension == C64Project.fileExtension else { return false }

        // Prompt to save current project if needed
        if isDirty, let current = activeProject {
            let choice = promptSave(projectName: current.name)
            switch choice {
            case .save:
                guard (try? saveProject()) != nil else { return false }
            case .discard:
                break
            case .cancel:
                return false
            }
        }

        do {
            var project = try C64Project.load(from: url)
            guard confirmClosingEditors() else { return false }
            if isProjectOpen {
                saveOutgoingSession()
                // Reopening the current project: pick up the session just saved.
                if url.standardizedFileURL == projectURL?.standardizedFileURL {
                    project = try C64Project.load(from: url)
                }
            }
            activeProject = project
            projectURL = url
            isDirty = false
            addToRecents(url)

            NotificationCenter.default.post(
                name: .projectDidOpen,
                object: self,
                userInfo: ["projectURL": url]
            )
            return true
        } catch {
            showError("Could not open project", detail: error.localizedDescription)
            return false
        }
    }

    // MARK: - Create

    /// Creates a new project at the given directory.
    /// Creates the directory and writes an initial `.c64proj` file.
    @discardableResult
    func createProject(name: String, at directory: URL) -> Bool {
        // Prompt to save current project if needed
        if isDirty, let current = activeProject {
            let choice = promptSave(projectName: current.name)
            switch choice {
            case .save:
                guard (try? saveProject()) != nil else { return false }
            case .discard:
                break
            case .cancel:
                return false
            }
        }

        guard confirmClosingEditors() else { return false }

        let projectFile = directory
            .appendingPathComponent(name)
            .appendingPathExtension(C64Project.fileExtension)

        do {
            try FileManager.default.createDirectory(at: directory,
                                                     withIntermediateDirectories: true)
            var project = C64Project(name: name)
            if let config = (NSApp.delegate as? AppDelegate)?.mainWindowController?.buildConfig {
                project.buildOptions = config.optionsForNewProject()
            }
            try project.save(to: projectFile)

            saveOutgoingSession()
            activeProject = project
            projectURL = projectFile
            isDirty = false
            addToRecents(projectFile)

            NotificationCenter.default.post(
                name: .projectDidOpen,
                object: self,
                userInfo: ["projectURL": projectFile]
            )
            return true
        } catch {
            showError("Could not create project", detail: error.localizedDescription)
            return false
        }
    }

    // MARK: - Save

    /// Saves the active project to its `.c64proj` file.
    /// - Throws: If there is no active project or the write fails.
    func saveProject() throws {
        guard let project = activeProject, let url = projectURL else {
            throw ProjectError.noActiveProject
        }
        try project.save(to: url)
        isDirty = false
    }

    // MARK: - Close

    /// Closes the active project. Caller is responsible for prompting to save first
    /// (use `promptSaveIfNeeded()` before calling this).
    func closeProject() {
        activeProject = nil
        projectURL = nil
        isDirty = false
        NotificationCenter.default.post(name: .projectDidClose, object: self)
    }

    // MARK: - Mutating the active project

    /// Updates the active project and marks it dirty.
    /// Use this for all mutations so dirty tracking remains consistent.
    func updateProject(_ block: (inout C64Project) -> Void) {
        guard var project = activeProject else { return }
        block(&project)
        activeProject = project
        isDirty = true
    }

    /// Puts the current editor session (open tabs, selected tab, breakpoints)
    /// into the project, to be written by the `saveProject()` that follows.
    func captureSession(openFilePaths: [URL], selectedTab: Int, breakpoints: [URL: [Int]]) {
        guard let session = makeSession(openFilePaths, selectedTab, breakpoints) else { return }
        updateProject { $0.session = session }
    }

    /// Writes the current editor session to the project file straight away.
    /// Used when the project closes, where nothing else would save it. Which
    /// tabs are open is not worth a prompt, so this does not mark the project
    /// dirty.
    func saveSession(openFilePaths: [URL], selectedTab: Int, breakpoints: [URL: [Int]]) {
        guard let url = projectURL,
              let session = makeSession(openFilePaths, selectedTab, breakpoints) else { return }
        activeProject?.session = session
        try? C64Project.updateSession(session, at: url)
    }

    private func makeSession(_ files: [URL], _ selectedTab: Int, _ breakpoints: [URL: [Int]]) -> ProjectSession? {
        guard let root = projectRoot else { return nil }
        var session = ProjectSession()
        session.openFiles   = files.map { ProjectSession.relativePath(for: $0, root: root) }
        session.selectedTab = selectedTab
        session.breakpoints = Dictionary(
            uniqueKeysWithValues: breakpoints.map { url, lines in
                (ProjectSession.relativePath(for: url, root: root), lines)
            }
        )
        return session
    }

    // MARK: - Applying project config to BuildConfiguration

    /// Switches a `BuildConfiguration` to the project's build options. Tool
    /// paths, and any ROM path the project leaves blank, stay global.
    func applyBuildOptions(to config: BuildConfiguration) {
        guard let options = activeProject?.buildOptions else { return }
        config.applyProject(options)
    }

    /// Stores the current `BuildConfiguration` in the project's build options.
    /// Call this when the user saves preferences while a project is open, and
    /// save the configuration afterwards: ROM paths can go to the global
    /// settings instead of the project.
    func captureBuildOptions(from config: BuildConfiguration) {
        updateProject { config.captureProject(into: &$0.buildOptions) }
    }

    // MARK: - Quit support

    enum SaveChoice { case save, discard, cancel }

    /// Shows a "You have unsaved changes" sheet. Returns the user's choice.
    func promptSave(projectName: String) -> SaveChoice {
        let alert = NSAlert()
        alert.messageText = "Save changes to \"\(projectName)\"?"
        alert.informativeText = "Your project changes will be lost if you don't save them."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")

        switch alert.runModal() {
        case .alertFirstButtonReturn:  return .save
        case .alertSecondButtonReturn: return .discard
        default:                       return .cancel
        }
    }

    /// Called from `applicationShouldTerminate`. Returns `false` if the user cancels.
    func promptSaveIfNeededOnQuit() -> Bool {
        guard isDirty, let project = activeProject else { return true }
        switch promptSave(projectName: project.name) {
        case .save:
            return (try? saveProject()) != nil
        case .discard:
            return true
        case .cancel:
            return false
        }
    }

    // MARK: - Private helpers

    /// Opening a project closes every editor tab without asking, so unsaved
    /// documents must be dealt with first. False if the user cancels.
    private func confirmClosingEditors() -> Bool {
        (NSApp.delegate as? AppDelegate)?.promptToSaveDirtyEditors() ?? true
    }

    /// Remembers the open tabs of the project about to be replaced.
    private func saveOutgoingSession() {
        (NSApp.delegate as? AppDelegate)?.saveProjectSession()
    }

    private func showError(_ message: String, detail: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = message
            alert.informativeText = detail
            alert.alertStyle = .critical
            alert.runModal()
        }
    }
}

// MARK: - Errors

enum ProjectError: LocalizedError {
    case noActiveProject
    case invalidFileExtension

    var errorDescription: String? {
        switch self {
        case .noActiveProject:      return "No project is currently open."
        case .invalidFileExtension: return "File must have a .\(C64Project.fileExtension) extension."
        }
    }
}

