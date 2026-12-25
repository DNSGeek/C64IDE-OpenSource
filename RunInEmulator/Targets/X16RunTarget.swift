import Foundation

// MARK: - X16RunTarget

/// Runs a PRG in x16emu, the Commander X16 emulator.
///
/// x16emu manages its own window and has no remote monitor protocol, so this
/// is a plain run target: no debugger, no memory access, no disk images.
@MainActor
final class X16RunTarget: NSObject, @MainActor RunTargetProtocol {

    // MARK: - RunTargetProtocol Conformance

    let runTarget: RunTarget = .x16emu
    var onLog:      ((String, MessageType) -> Void)?
    var onDidStart: (() -> Void)?
    var onDidStop:  (() -> Void)?

    private(set) var isRunning: Bool = false

    // MARK: - State

    private let binaryPath: String
    private let extraArgs:  [String]

    private var process: Process?

    // MARK: - Init

    init(config: BuildConfiguration) {
        self.binaryPath = config.x16emuBinaryPath
        self.extraArgs  = config.x16emuExtraArgs
        super.init()
    }

    // MARK: - RunTargetProtocol

    func run(options: RunOptions) throws {
        stop()  // terminate any previous instance

        guard !binaryPath.isEmpty else {
            throw RunTargetError.notConfigured("x16emu")
        }
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else {
            throw RunTargetError.binaryNotFound(binaryPath)
        }

        if options.diskPlan?.hasMounts == true {
            log("x16emu cannot mount D64 or D81 images, so the project's disks are not "
              + "attached. Loading the program directly.", .warning)
        }

        let args = Self.arguments(prgURL: options.prgURL,
                                  autoRun: options.autoRun,
                                  extraArgs: extraArgs)

        log("Launching \(runTarget.displayName): \(options.prgURL.lastPathComponent)", .info)
        log("\(runTarget.displayName) args: \(args.joined(separator: " "))", .plain)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        proc.arguments = args
        // Also x16emu's default host filesystem root, so LOAD and OPEN on
        // device 8 see the files next to the built program.
        proc.currentDirectoryURL = options.prgURL.deletingLastPathComponent()

        // x16emu reports its errors ("Cannot open ...") on stdout, so both
        // streams go to the build log.
        let outputPipe = Pipe()
        proc.standardOutput = outputPipe
        proc.standardError  = outputPipe
        outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                // End of file: without this the handler is called forever.
                handle.readabilityHandler = nil
                return
            }
            let text = String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in self?.log("x16emu: \(text)", .plain) }
        }

        proc.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.handleTermination(of: ended) }
            }
        }

        try proc.run()
        process   = proc
        isRunning = true

        log("\(runTarget.displayName) running (PID \(proc.processIdentifier))", .success)
        if !options.autoRun {
            log("Loaded in x16emu. Type RUN to start.", .info)
        }
        onDidStart?()
    }

    /// Terminates x16emu. Clearing `process` makes `handleTermination` ignore
    /// it, so a deliberate stop is not reported as a crash and does not fire
    /// `onDidStop`.
    func stop() {
        if let proc = process, proc.isRunning {
            proc.terminate()
            log("\(runTarget.displayName) terminated.", .info)
        }
        process   = nil
        isRunning = false
    }

    // MARK: - Arguments

    /// Builds the x16emu command line.
    ///
    /// The PRG is passed relative to the working directory because x16emu
    /// reads everything after the first comma in the `-prg` value as an
    /// override load address, so a comma in any parent folder's name would
    /// make it look for the wrong file.
    nonisolated static func arguments(prgURL: URL, autoRun: Bool, extraArgs: [String] = []) -> [String] {
        var args = ["-prg", "./" + prgURL.lastPathComponent]
        if autoRun { args.append("-run") }
        return args + extraArgs
    }

    // MARK: - Private

    /// Reports how x16emu ended. Ignores a process that was stopped on purpose
    /// or already replaced by a newer run.
    private func handleTermination(of ended: Process) {
        guard ended === process else { return }
        let code  = ended.terminationStatus
        process   = nil
        isRunning = false

        if ended.terminationReason == .uncaughtSignal {
            log("\(runTarget.displayName) was killed by signal \(code)", .error)
        } else if code != 0 {
            log("\(runTarget.displayName) exited with error (code \(code))", .error)
        } else {
            log("\(runTarget.displayName) exited normally.", .info)
        }
        onDidStop?()
    }

    private func log(_ message: String, _ type: MessageType) {
        onLog?(message, type)
    }
}
