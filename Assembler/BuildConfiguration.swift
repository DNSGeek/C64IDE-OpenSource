//  BuildConfiguration.swift
//  C64 IDE
//
//  Persistent build configuration. Stores paths to toolchains, emulator binaries,
//  linker options, debug settings, and platform-specific flags.

import Foundation

/// Persistent build configuration for the IDE.
class BuildConfiguration: Codable {

    // MARK: - Toolchain Paths

    /// Path to the ca65 assembler binary.
    var ca65Path: String = "/usr/local/bin/ca65"

    /// Path to the ld65 linker binary.
    var ld65Path: String = "/usr/local/bin/ld65"

    /// Path to the cc65 C compiler (optional, reserved for future use).
    var cc65Path: String = "/usr/local/bin/cc65"

    // MARK: - Emulator Paths

    /// Path to VICE x64sc emulator.
    var vicePath: String = "/Applications/VICE/x64sc.app/Contents/MacOS/x64sc"

    /// Path to VICE x128 emulator (C128). Used when the active dialect targets C128.
    var x128Path: String = "/Applications/VICE/x128.app/Contents/MacOS/x128"

    /// Path to VICE xpet emulator (PET). Used when the active dialect targets PET.
    var xpetPath: String = "/Applications/VICE/xpet.app/Contents/MacOS/xpet"

    /// Path to VICE xvic emulator (VIC-20). Used when the active dialect targets
    /// the VIC-20, e.g. the Super Expander.
    var xvicPath: String = "/Applications/VICE/xvic.app/Contents/MacOS/xvic"

    /// Path to VICE xplus4 emulator (Plus/4, C16). Used when the active dialect
    /// targets the Plus/4, i.e. BASIC 3.5.
    var xplus4Path: String = "/Applications/VICE/xplus4.app/Contents/MacOS/xplus4"

    /// Optional VIC-20 Super Expander cartridge ROM image, passed to xvic as
    /// `-cartse`. Without it the VIC-20 boots with expansion RAM but no Super
    /// Expander keywords, so SE programs load and then fail with ?SYNTAX ERROR.
    var xvicSuperExpanderROM: String = ""

    /// Path to xemu's MEGA65 emulator binary (xmega65).
    var xemuPath: String = "/usr/local/bin/xmega65"

    /// Path to x16emu, the Commander X16 emulator, or to the folder holding it.
    /// Empty by default: it ships as a zip with no standard install location.
    var x16emuPath: String = ""

    /// The x16emu binary `x16emuPath` refers to. x16emu is distributed as a
    /// folder with the binary and its `rom.bin` side by side, so a path to
    /// that folder is accepted too.
    var x16emuBinaryPath: String {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: x16emuPath, isDirectory: &isDirectory),
              isDirectory.boolValue else { return x16emuPath }
        return (x16emuPath as NSString).appendingPathComponent("x16emu")
    }

    /// Path to the MEGA65 `etherload` utility, used to send builds to real
    /// hardware. Empty means "auto-detect" — see `MEGA65Client.autoDetectPath()`.
    var etherloadPath: String = ""

    // MARK: - Build Settings

    /// Default output directory (relative to source file).
    var outputDirectory: String = "build"

    /// Additional ca65 include paths.
    var includePaths: [String] = []

    /// Additional ca65 defines.
    var defines: [String: String] = [:]

    /// Target platform for ca65 (e.g., "c64", "c128", "plus4").
    var targetPlatform: String = "c64"

    /// Custom linker config file path. `nil` uses built-in C64 config.
    var customLinkerConfig: String? = nil

    /// Whether to generate debug info (.dbg).
    var generateDebugInfo: Bool = true

    /// Whether to generate a listing file (.lst).
    var generateListing: Bool = false

    // MARK: - Emulator Settings

    /// VICE launch arguments.
    var viceExtraArgs: [String] = []

    /// Extra xemu (xmega65) launch arguments. Appended after auto-generated flags.
    var xemuExtraArgs: [String] = []

    /// Extra x16emu launch arguments. Appended after auto-generated flags.
    var x16emuExtraArgs: [String] = []

    /// Extra `etherload` arguments. Appended after the generated mode flags and
    /// before the PRG path. Flag spelling differs between etherload builds, so
    /// this is the escape hatch that avoids a code change.
    var etherloadExtraArgs: [String] = []

    /// MEGA65 hostname or IP, passed to etherload as `-i <host>`. Empty uses
    /// etherload's own discovery, which only works when the machine is
    /// reachable by broadcast on the same subnet.
    var mega65Host: String = ""

    /// Auto-run program after loading in VICE or x16emu.
    var viceAutoRun: Bool = true

    /// Strip unnecessary whitespace when tokenizing BASIC.
    var basicStripWhitespace: Bool = false

    /// VICE ROM images (empty strings use VICE defaults).
    var viceKernalROM: String = ""
    var viceBasicROM: String = ""
    var viceChargenROM: String = ""

    /// C64 model for VICE (empty = default).
    var viceC64Model: String = ""

    /// SID model: 0 = 6581, 1 = 8580, 2 = 8580 + digiboost.
    var viceSIDModel: Int = 0

    /// PAL or NTSC video standard.
    var viceVideoStandard: String = "pal"

    /// Preferred emulator for C64 targets.
    var preferredC64Emulator: RunTarget = .vc64

    // MARK: - Project Overrides

    /// The global values of the settings an open project replaces, or nil when
    /// no project is open. `save()` writes these instead of the project's
    /// values, so one project's options never become the global ones.
    private(set) var globalOptions: ProjectBuildOptions?

    // MARK: - Decoding

    /// Every persisted setting. `globalOptions` is left out: it only describes
    /// the current session.
    private enum CodingKeys: String, CodingKey {
        case ca65Path, ld65Path, cc65Path, vicePath
        case x128Path, xpetPath, xvicPath, xplus4Path
        case xvicSuperExpanderROM, xemuPath, x16emuPath, etherloadPath
        case outputDirectory, includePaths, defines, targetPlatform
        case customLinkerConfig, generateDebugInfo, generateListing, viceExtraArgs
        case xemuExtraArgs, x16emuExtraArgs, etherloadExtraArgs, mega65Host
        case viceAutoRun, basicStripWhitespace, viceKernalROM, viceBasicROM
        case viceChargenROM, viceC64Model, viceSIDModel, viceVideoStandard
        case preferredC64Emulator
    }

    init() {}

    /// Decodes tolerantly: every key is optional and falls back to its default.
    ///
    /// The synthesized `init(from:)` throws `keyNotFound` for any property
    /// missing from the JSON, and `load()` turns a throw into "start from
    /// defaults" — so adding a single new setting would have silently discarded
    /// every path the user had configured. Decoding key by key keeps old
    /// configuration files loadable as the schema grows, and a field whose type
    /// changed falls back to its default instead of taking the file down.
    required init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }

        ca65Path  = value(.ca65Path,  ca65Path)
        ld65Path  = value(.ld65Path,  ld65Path)
        cc65Path  = value(.cc65Path,  cc65Path)

        vicePath  = value(.vicePath,  vicePath)
        x128Path  = value(.x128Path,  x128Path)
        xpetPath  = value(.xpetPath,  xpetPath)
        xvicPath  = value(.xvicPath,  xvicPath)
        xplus4Path = value(.xplus4Path, xplus4Path)
        xemuPath  = value(.xemuPath,  xemuPath)
        x16emuPath = value(.x16emuPath, x16emuPath)
        etherloadPath = value(.etherloadPath, etherloadPath)
        xvicSuperExpanderROM = value(.xvicSuperExpanderROM, xvicSuperExpanderROM)

        outputDirectory   = value(.outputDirectory, outputDirectory)
        includePaths      = value(.includePaths, includePaths)
        defines           = value(.defines, defines)
        targetPlatform    = value(.targetPlatform, targetPlatform)
        customLinkerConfig = (try? c.decodeIfPresent(String.self, forKey: .customLinkerConfig)) ?? nil
        generateDebugInfo = value(.generateDebugInfo, generateDebugInfo)
        generateListing   = value(.generateListing, generateListing)

        viceExtraArgs        = value(.viceExtraArgs, viceExtraArgs)
        xemuExtraArgs        = value(.xemuExtraArgs, xemuExtraArgs)
        x16emuExtraArgs      = value(.x16emuExtraArgs, x16emuExtraArgs)
        etherloadExtraArgs   = value(.etherloadExtraArgs, etherloadExtraArgs)
        mega65Host           = value(.mega65Host, mega65Host)
        viceAutoRun          = value(.viceAutoRun, viceAutoRun)
        basicStripWhitespace = value(.basicStripWhitespace, basicStripWhitespace)
        viceKernalROM        = value(.viceKernalROM, viceKernalROM)
        viceBasicROM         = value(.viceBasicROM, viceBasicROM)
        viceChargenROM       = value(.viceChargenROM, viceChargenROM)
        viceC64Model         = value(.viceC64Model, viceC64Model)
        viceSIDModel         = value(.viceSIDModel, viceSIDModel)
        viceVideoStandard    = value(.viceVideoStandard, viceVideoStandard)
        preferredC64Emulator = value(.preferredC64Emulator, preferredC64Emulator)
    }

    // MARK: - Persistence

    private static let configFileName = "c64ide_build.json"

    private static var configURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("C64IDE", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(configFileName)
    }

    /// UserDefaults key the MEGA65 panel used before etherload moved in here
    /// with every other tool path.
    private static let legacyEtherloadDefaultsKey = "mega65EtherloadPath"

    /// Loads configuration from disk. Returns defaults if the file is missing or invalid.
    static func load() -> BuildConfiguration {
        let url = configURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(BuildConfiguration.self, from: data) else {
            let fresh = BuildConfiguration()
            fresh.adoptLegacyEtherloadPath()
            return fresh
        }
        config.adoptLegacyEtherloadPath()
        return config
    }

    /// Carries a previously configured etherload path over from UserDefaults so
    /// existing users don't silently lose the setting.
    private func adoptLegacyEtherloadPath() {
        guard etherloadPath.isEmpty,
              let legacy = UserDefaults.standard.string(forKey: Self.legacyEtherloadDefaultsKey)?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
              !legacy.isEmpty else { return }

        etherloadPath = legacy
        save()
        UserDefaults.standard.removeObject(forKey: Self.legacyEtherloadDefaultsKey)
    }

    /// Saves the current configuration to disk atomically.
    func save() {
        guard let data = try? JSONEncoder().encode(persistedCopy()) else { return }
        try? data.write(to: Self.configURL, options: .atomic)
    }

    /// What belongs in the global settings file: this configuration without
    /// the open project's overrides.
    func persistedCopy() throws -> BuildConfiguration {
        guard let globalOptions else { return self }
        let copy = try JSONDecoder().decode(BuildConfiguration.self, from: JSONEncoder().encode(self))
        copy.setOptions(globalOptions)
        return copy
    }

    // MARK: - Applying Projects

    /// ROM paths point at files on this machine, so a project only stores one
    /// when it needs a different ROM. A blank path means "use the global one".
    private static let romPaths: [(global: ReferenceWritableKeyPath<BuildConfiguration, String>,
                                   project: WritableKeyPath<ProjectBuildOptions, String>)] = [
        (\.viceKernalROM,  \.viceKernalROM),
        (\.viceBasicROM,   \.viceBasicROM),
        (\.viceChargenROM, \.viceChargenROM),
    ]

    /// Switches to a project's build options, remembering the global ones.
    func applyProject(_ options: ProjectBuildOptions) {
        let global = globalOptions ?? currentOptions()
        globalOptions = global

        var effective = options
        for rom in Self.romPaths where effective[keyPath: rom.project].isEmpty {
            effective[keyPath: rom.project] = global[keyPath: rom.project]
        }
        setOptions(effective)
    }

    /// Returns to the global settings when the project closes.
    func removeProject() {
        guard let global = globalOptions else { return }
        globalOptions = nil
        setOptions(global)
    }

    /// Stores the current settings in the open project's options. A ROM path
    /// goes to the project if it already has its own, otherwise to the global
    /// settings, so it only has to be entered once.
    func captureProject(into options: inout ProjectBuildOptions) {
        var global = globalOptions ?? currentOptions()
        var captured = currentOptions()
        captured.diskOutput           = options.diskOutput
        captured.preferredC64Emulator = options.preferredC64Emulator

        for rom in Self.romPaths {
            if options[keyPath: rom.project].isEmpty {
                global[keyPath: rom.project]   = captured[keyPath: rom.project]
                captured[keyPath: rom.project] = ""
            } else if captured[keyPath: rom.project].isEmpty {
                // The project gave up its own ROM: use the global one again.
                self[keyPath: rom.global] = global[keyPath: rom.project]
            }
        }
        globalOptions = global
        options = captured
    }

    /// Build options for a new project: the global value of everything the
    /// Preferences window offers. ROM paths stay blank and so follow the
    /// global ones.
    func optionsForNewProject() -> ProjectBuildOptions {
        let global = globalOptions ?? currentOptions()
        var options = ProjectBuildOptions()
        options.generateDebugInfo    = global.generateDebugInfo
        options.generateListing      = global.generateListing
        options.basicStripWhitespace = global.basicStripWhitespace
        options.viceAutoRun          = global.viceAutoRun
        options.viceC64Model         = global.viceC64Model
        options.viceSIDModel         = global.viceSIDModel
        options.viceVideoStandard    = global.viceVideoStandard
        return options
    }

    private func currentOptions() -> ProjectBuildOptions {
        var options = ProjectBuildOptions()
        options.outputDirectory      = outputDirectory
        options.generateDebugInfo    = generateDebugInfo
        options.generateListing      = generateListing
        options.basicStripWhitespace = basicStripWhitespace
        options.includePaths         = includePaths
        options.defines              = defines
        options.targetPlatform       = targetPlatform
        options.customLinkerConfig   = customLinkerConfig
        options.viceAutoRun          = viceAutoRun
        options.viceExtraArgs        = viceExtraArgs
        options.viceC64Model         = viceC64Model
        options.viceSIDModel         = viceSIDModel
        options.viceVideoStandard    = viceVideoStandard
        options.viceKernalROM        = viceKernalROM
        options.viceBasicROM         = viceBasicROM
        options.viceChargenROM       = viceChargenROM
        return options
    }

    private func setOptions(_ options: ProjectBuildOptions) {
        outputDirectory      = options.outputDirectory
        generateDebugInfo    = options.generateDebugInfo
        generateListing      = options.generateListing
        basicStripWhitespace = options.basicStripWhitespace
        includePaths         = options.includePaths
        defines              = options.defines
        targetPlatform       = options.targetPlatform
        customLinkerConfig   = options.customLinkerConfig
        viceAutoRun          = options.viceAutoRun
        viceExtraArgs        = options.viceExtraArgs
        viceC64Model         = options.viceC64Model
        viceSIDModel         = options.viceSIDModel
        viceVideoStandard    = options.viceVideoStandard
        viceKernalROM        = options.viceKernalROM
        viceBasicROM         = options.viceBasicROM
        viceChargenROM       = options.viceChargenROM
    }

    // MARK: - Validation

    /// Validates required tool paths for a specific run target.
    /// - Parameter target: The emulator target the user intends to launch.
    ///   Only that target's binary is validated. Pass `nil` to validate only the toolchain.
    /// - Returns: An array of error messages for missing or non-executable files.
    func validatePaths(for target: RunTarget? = nil) -> [String] {
        var errors: [String] = []

        // Toolchain — always required for assembly builds.
        if !FileManager.default.isExecutableFile(atPath: ca65Path) {
            errors.append("ca65 not found at: \(ca65Path)")
        }
        if !FileManager.default.isExecutableFile(atPath: ld65Path) {
            errors.append("ld65 not found at: \(ld65Path)")
        }

        // Emulator binary — only validate the one we're actually going to launch.
        // Target-aware validation prevents spurious "emulator not found" errors
        // when the user runs a target that doesn't require that emulator.
        switch target {
        case .viceX64sc:
            if !FileManager.default.isExecutableFile(atPath: vicePath) {
                let alternatives = [
                    "/Applications/VICE/x64sc.app/Contents/MacOS/x64sc",
                    "/opt/homebrew/bin/x64sc",
                    "/usr/local/bin/x64sc",
                ]
                if let found = alternatives.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
                    // Self-heal: adopt the working binary for this session so the
                    // launch that follows validation actually uses it. Previously
                    // we suppressed the error here but kept the stale vicePath,
                    // so validation passed and the launch then failed anyway.
                    // Intentionally not persisted - Preferences and autoDetect()
                    // remain the ways to save a path change.
                    vicePath = found
                } else {
                    errors.append("VICE (x64sc) not found at: \(vicePath)")
                }
            }
        case .viceX128:
            if !x128Path.isEmpty && !FileManager.default.isExecutableFile(atPath: x128Path) {
                errors.append("VICE (x128) not found at: \(x128Path)")
            }
        case .viceXpet:
            if !xpetPath.isEmpty && !FileManager.default.isExecutableFile(atPath: xpetPath) {
                errors.append("VICE (xpet) not found at: \(xpetPath)")
            }
        case .viceXvic:
            if !xvicPath.isEmpty && !FileManager.default.isExecutableFile(atPath: xvicPath) {
                errors.append("VICE (xvic) not found at: \(xvicPath)")
            }
        case .viceXplus4:
            if !xplus4Path.isEmpty && !FileManager.default.isExecutableFile(atPath: xplus4Path) {
                errors.append("VICE (xplus4) not found at: \(xplus4Path)")
            }
        case .x16emu:
            if x16emuPath.isEmpty {
                errors.append("The x16emu path is not set. Choose it in Preferences, under Tool Paths.")
            } else if !FileManager.default.isExecutableFile(atPath: x16emuBinaryPath) {
                errors.append("x16emu not found at: \(x16emuBinaryPath)")
            }
        case .xemu:
            if !xemuPath.isEmpty && !FileManager.default.isExecutableFile(atPath: xemuPath) {
                errors.append("xemu (xmega65) not found at: \(xemuPath)")
            }
        case .mega65:
            // Hardware delivery: the binary is what has to exist. An empty
            // path is legal — the client auto-detects — so only complain when
            // both the configured path and auto-detection come up short.
            if !etherloadPath.isEmpty {
                if !FileManager.default.isExecutableFile(atPath: etherloadPath) {
                    errors.append("etherload not found at: \(etherloadPath)")
                }
            } else if ExternalTool.locate(MEGA65Client.binaryName,
                                          extraCandidates: MEGA65Client.extraCandidates) == nil {
                errors.append("etherload not found. Set its path in MEGA65 Settings.")
            }
        case .vc64, .u64, .none:
            break
        }

        return errors
    }

    /// Auto-detects tool paths from common locations and Homebrew installations.
    func autoDetect() {
        let ca65Candidates = [
            "/opt/homebrew/bin/ca65",
            "/usr/local/bin/ca65",
            "\(NSHomeDirectory())/.local/bin/ca65",
        ]
        for path in ca65Candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                ca65Path = path
                let ld65 = (path as NSString).deletingLastPathComponent + "/ld65"
                if FileManager.default.isExecutableFile(atPath: ld65) {
                    ld65Path = ld65
                }
                break
            }
        }

        let viceCandidates = [
            "/Applications/VICE/x64sc.app/Contents/MacOS/x64sc",
            "/opt/homebrew/bin/x64sc",
            "/usr/local/bin/x64sc",
        ]
        for path in viceCandidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                vicePath = path
                break
            }
        }

        let x128Candidates = [
            "/Applications/VICE/x128.app/Contents/MacOS/x128",
            "/opt/homebrew/bin/x128",
            "/usr/local/bin/x128",
        ]
        for path in x128Candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                x128Path = path
                break
            }
        }

        let xpetCandidates = [
            "/Applications/VICE/xpet.app/Contents/MacOS/xpet",
            "/opt/homebrew/bin/xpet",
            "/usr/local/bin/xpet",
        ]
        for path in xpetCandidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                xpetPath = path
                break
            }
        }

        let xvicCandidates = [
            "/Applications/VICE/xvic.app/Contents/MacOS/xvic",
            "/opt/homebrew/bin/xvic",
            "/usr/local/bin/xvic",
        ]
        for path in xvicCandidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                xvicPath = path
                break
            }
        }

        let xplus4Candidates = [
            "/Applications/VICE/xplus4.app/Contents/MacOS/xplus4",
            "/opt/homebrew/bin/xplus4",
            "/usr/local/bin/xplus4",
        ]
        for path in xplus4Candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                xplus4Path = path
                break
            }
        }

        // x16emu - usually unzipped somewhere of the user's choosing, so a path
        // that already works is kept and only a missing one is searched for.
        if x16emuPath.isEmpty || !FileManager.default.isExecutableFile(atPath: x16emuBinaryPath),
           let found = ExternalTool.locate("x16emu") {
            x16emuPath = found
        }

        // xemu — handles DEB package renaming and Homebrew/manual builds.
        let xemuCandidates = [
            "/opt/homebrew/bin/xmega65",
            "/usr/local/bin/xmega65",
            "/opt/homebrew/bin/xemu-xmega65",
            "/usr/local/bin/xemu-xmega65",
            "/Applications/Xemu.app/Contents/MacOS/xmega65",
        ]
        for path in xemuCandidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                xemuPath = path
                break
            }
        }

        // etherload — MEGA65 hardware delivery. Left empty when absent so the
        // client keeps auto-detecting after the user installs it later.
        if let etherload = ExternalTool.locate(MEGA65Client.binaryName,
                                               extraCandidates: MEGA65Client.extraCandidates) {
            etherloadPath = etherload
        }
    }
}

