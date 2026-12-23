import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PlantUMLServiceError: LocalizedError, Sendable {
    case missingJavaRuntime
    case missingPlantUMLJar
    case serverStartupFailed(String)
    case syntaxError(DiagramSyntaxError)
    case renderFailed(String)
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingJavaRuntime:
            return "Java runtime not found. Install OpenJDK (`brew install openjdk`) to render PlantUML diagrams."
        case .missingPlantUMLJar:
            return "plantuml.jar was not found inside the application bundle or Homebrew installation."
        case .serverStartupFailed(let detail):
            return "Failed to start local PlantUML rendering engine: \(detail)"
        case .syntaxError(let err):
            return "PlantUML syntax error at line \(err.line): \(err.message)"
        case .renderFailed(let detail):
            return "Diagram render failed: \(detail)"
        case .exportFailed(let detail):
            return "Image export failed: \(detail)"
        }
    }
}

private struct RecordedPicoWebPID: Codable, Sendable {
    let childPID: Int32
    let parentPID: Int32
    let port: Int
}

private final class PicoWebProcessRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcess: Process?
    private var activePID: pid_t?
    private var activePort: Int?

    var currentPID: pid_t? {
        lock.lock()
        let pid = activePID
        lock.unlock()
        return pid
    }

    static func registryFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Topograph", isDirectory: true)
            .appendingPathComponent("picoweb-pids.json", isDirectory: false)
    }

    func register(process: Process, port: Int) {
        let pid = process.processIdentifier
        lock.lock()
        activeProcess = process
        activePID = pid
        activePort = port
        lock.unlock()

        Self.appendRecord(RecordedPicoWebPID(childPID: pid, parentPID: getpid(), port: port))
    }

    func terminateSynchronously() {
        lock.lock()
        let proc = activeProcess
        let pid = activePID
        activeProcess = nil
        activePID = nil
        activePort = nil
        lock.unlock()

        guard proc != nil || pid != nil else { return }

        if let proc, proc.isRunning {
            proc.terminate()
        } else if let pid, Darwin.kill(pid, 0) == 0 {
            Darwin.kill(pid, SIGTERM)
        }

        if let pid {
            var waited = 0
            while waited < 12 {
                let alive = (proc?.isRunning == true) || (Darwin.kill(pid, 0) == 0)
                if !alive { break }
                usleep(20_000)
                waited += 1
            }
            if (proc?.isRunning == true) || (Darwin.kill(pid, 0) == 0) {
                Darwin.kill(pid, SIGKILL)
                proc?.waitUntilExit()
            }
            Self.removeRecord(childPID: pid)
        } else if let proc, proc.isRunning {
            proc.waitUntilExit()
        }
    }

    static func loadRecords() -> [RecordedPicoWebPID] {
        let url = registryFileURL()
        guard let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([RecordedPicoWebPID].self, from: data) else {
            return []
        }
        return records
    }

    static func saveRecords(_ records: [RecordedPicoWebPID]) {
        let url = registryFileURL()
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static let fileLock = NSLock()

    private static func appendRecord(_ record: RecordedPicoWebPID) {
        fileLock.lock()
        defer { fileLock.unlock() }
        var records = loadRecords().filter { $0.childPID != record.childPID && Darwin.kill($0.childPID, 0) == 0 }
        records.append(record)
        saveRecords(records)
    }

    private static func removeRecord(childPID: pid_t) {
        fileLock.lock()
        defer { fileLock.unlock() }
        let records = loadRecords().filter { $0.childPID != childPID && Darwin.kill($0.childPID, 0) == 0 }
        saveRecords(records)
    }

    static func terminatePIDIfMatches(_ pid: pid_t) {
        guard pid > 1 else { return }
        if Darwin.kill(pid, 0) != 0 { return }
        Darwin.kill(pid, SIGTERM)
        var waited = 0
        while waited < 12 && Darwin.kill(pid, 0) == 0 {
            usleep(20_000)
            waited += 1
        }
        if Darwin.kill(pid, 0) == 0 {
            Darwin.kill(pid, SIGKILL)
        }
    }

    static func readProcessOutput(executable: String, arguments: [String]) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return "" }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func terminateAllOwnedByCurrentProcess() {
        let myPID = getpid()
        fileLock.lock()
        let records = loadRecords()
        var kept: [RecordedPicoWebPID] = []
        var owned: [pid_t] = []
        for rec in records {
            if rec.parentPID == myPID {
                owned.append(rec.childPID)
            } else if Darwin.kill(rec.childPID, 0) == 0 {
                kept.append(rec)
            }
        }
        saveRecords(kept)
        fileLock.unlock()

        for pid in owned {
            terminatePIDIfMatches(pid)
        }
    }

    static func reapOrphans() {
        let myPID = getpid()

        // 1. Reap tracked PIDs whose owning parent process no longer exists
        fileLock.lock()
        let records = loadRecords()
        var kept: [RecordedPicoWebPID] = []
        var pidsToReap: [pid_t] = []

        for rec in records {
            let childAlive = Darwin.kill(rec.childPID, 0) == 0
            if !childAlive {
                continue
            }
            if rec.parentPID == myPID {
                kept.append(rec)
                continue
            }
            let parentCheck = Darwin.kill(rec.parentPID, 0)
            let parentDead = (parentCheck != 0 && errno == ESRCH)
            if parentDead {
                pidsToReap.append(rec.childPID)
            } else {
                kept.append(rec)
            }
        }
        saveRecords(kept)
        fileLock.unlock()

        for pid in pidsToReap {
            let cmd = readProcessOutput(executable: "/bin/ps", arguments: ["-p", "\(pid)", "-o", "command="])
            if cmd.contains("plantuml.jar") && cmd.contains("-picoweb") {
                terminatePIDIfMatches(pid)
            }
        }

        // 2. Reap reparented orphans (ppid == 1) belonging to Topograph's bundled plantuml.jar
        let psAll = readProcessOutput(executable: "/bin/ps", arguments: ["-eo", "pid=,ppid=,command="])
        for line in psAll.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 3,
                  let pid = Int32(parts[0]),
                  let ppid = Int32(parts[1]),
                  ppid == 1 else {
                continue
            }
            let cmd = String(parts[2])
            if cmd.contains("Topograph.app/Contents/Resources/plantuml.jar") && cmd.contains("-picoweb:") {
                terminatePIDIfMatches(pid)
            }
        }
    }
}

public actor PlantUMLRenderService {
    private var serverProcess: Process?
    private var serverPort: Int?
    private var launchGeneration: UInt64 = 0
    private var launchTask: Task<Int, Error>?
    private let processRegistry = PicoWebProcessRegistry()
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    deinit {
        processRegistry.terminateSynchronously()
    }

    public nonisolated var activeServerPID: pid_t? {
        processRegistry.currentPID
    }

    public nonisolated func terminateSynchronously() {
        processRegistry.terminateSynchronously()
    }

    public static func reapOrphanedPicoWebProcesses() {
        PicoWebProcessRegistry.reapOrphans()
    }

    public static func terminateAllOwnedPicoWebProcesses() {
        PicoWebProcessRegistry.terminateAllOwnedByCurrentProcess()
    }

    private func terminateServerImmediately() {
        launchGeneration &+= 1
        launchTask?.cancel()
        launchTask = nil
        serverProcess = nil
        serverPort = nil
        processRegistry.terminateSynchronously()
    }

    public func shutdown() async {
        launchGeneration &+= 1
        launchTask?.cancel()
        launchTask = nil
        serverProcess = nil
        serverPort = nil
        processRegistry.terminateSynchronously()
    }

    public func renderSVG(source: String, documentURL: URL? = nil) async throws -> RenderResult {
        let start = DispatchTime.now()

        if needsLocalFileIncludePipe(source: source, documentURL: documentURL), let docURL = documentURL {
            let svgData = try await renderViaPipe(
                source: source,
                formatFlag: "-tsvg",
                workingDirectory: docURL.deletingLastPathComponent()
            )
            let svgString = String(data: svgData, encoding: .utf8) ?? ""
            let dims = parseSVGDimensions(svgString)
            let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
            return RenderResult(
                svgData: svgData,
                svgString: svgString,
                diagramWidth: dims.width,
                diagramHeight: dims.height,
                diagramDescription: nil,
                syntaxError: nil,
                renderDurationMs: elapsedMs,
                sourceLineOffset: 0
            )
        }

        let payload = PlantUMLTranscoder.prepareAndEncode(source)
        let (data, httpResponse) = try await fetchFromPicoWeb(pathPrefix: "/plantuml/svg/", encodedPayload: payload.encoded)

        let svgString = String(data: data, encoding: .utf8) ?? ""
        let headerWidth = httpResponse.value(forHTTPHeaderField: "X-PlantUML-Diagram-Width").flatMap(Int.init)
        let headerHeight = httpResponse.value(forHTTPHeaderField: "X-PlantUML-Diagram-Height").flatMap(Int.init)
        let description = httpResponse.value(forHTTPHeaderField: "X-PlantUML-Diagram-Description")
        let errorMsg = httpResponse.value(forHTTPHeaderField: "X-PlantUML-Diagram-Error")
        let errorLineRaw = httpResponse.value(forHTTPHeaderField: "X-PlantUML-Diagram-Error-Line").flatMap(Int.init)

        let syntaxError: DiagramSyntaxError?
        if let errorMsg, !errorMsg.isEmpty {
            let line = max(1, (errorLineRaw ?? 1) + payload.leadingTrimmedLines)
            syntaxError = DiagramSyntaxError(line: line, message: errorMsg)
        } else if httpResponse.statusCode >= 400 {
            syntaxError = DiagramSyntaxError(line: 1, message: "PlantUML syntax error (HTTP \(httpResponse.statusCode))")
        } else {
            syntaxError = nil
        }

        let fallbackDims = parseSVGDimensions(svgString)
        let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)

        return RenderResult(
            svgData: data,
            svgString: svgString,
            diagramWidth: headerWidth ?? fallbackDims.width,
            diagramHeight: headerHeight ?? fallbackDims.height,
            diagramDescription: description,
            syntaxError: syntaxError,
            renderDurationMs: elapsedMs,
            sourceLineOffset: payload.leadingTrimmedLines
        )
    }

    public func exportHighResJPEG(
        source: String,
        baseWidth: Int,
        options: JPEGExportOptions,
        documentURL: URL? = nil
    ) async throws -> JPEGExportResult {
        let rendered = try await renderPNGBytesAndDPI(
            source: source,
            baseWidth: baseWidth,
            sizingMode: options.sizingMode,
            documentURL: documentURL
        )

        let jpegRes = try Self.compositePNGToJPEG(
            pngData: rendered.pngData,
            quality: options.quality,
            backgroundColorHex: options.backgroundColorHex,
            dpi: rendered.effectiveDPI
        )
        return jpegRes
    }

    public static func computeExportMetrics(
        baseWidth: Int,
        baseHeight: Int,
        sizingMode: JPEGSizingMode
    ) -> (pixelWidth: Int, pixelHeight: Int, effectiveDPI: Int) {
        let safeW = max(1, baseWidth)
        let safeH = max(1, baseHeight)

        switch sizingMode {
        case .scaleMultiplier(let mult):
            let clamped = max(1.0, min(8.0, mult))
            let dpi = max(72, min(1200, Int((96.0 * clamped).rounded())))
            let outW = max(1, Int((Double(safeW) * clamped).rounded()))
            let outH = max(1, Int((Double(safeH) * clamped).rounded()))
            return (outW, outH, dpi)

        case .customPixelWidth(let targetWidth):
            let clampedTarget = max(200, min(10000, targetWidth))
            let ratio = Double(clampedTarget) / Double(safeW)
            let dpi = max(72, min(1440, Int((96.0 * ratio).rounded())))
            let outH = max(1, Int((Double(safeH) * ratio).rounded()))
            return (clampedTarget, outH, dpi)
        }
    }

    public func exportHighResPNG(
        source: String,
        baseWidth: Int = 0,
        sizingMode: JPEGSizingMode = .scaleMultiplier(2.0),
        documentURL: URL? = nil
    ) async throws -> PNGExportResult {
        let rendered = try await renderPNGBytesAndDPI(
            source: source,
            baseWidth: baseWidth,
            sizingMode: sizingMode,
            documentURL: documentURL
        )

        guard let imgSource = CGImageSourceCreateWithData(rendered.pngData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(imgSource, 0, nil),
              cgImage.width > 0 && cgImage.height > 0 else {
            throw PlantUMLServiceError.exportFailed("Unable to decode rendered PNG raster.")
        }

        return PNGExportResult(
            pngData: rendered.pngData,
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            effectiveDPI: rendered.effectiveDPI
        )
    }

    public func exportPNG(
        source: String,
        baseWidth: Int,
        scaleMultiplier: Double = 2.0,
        documentURL: URL? = nil
    ) async throws -> Data {
        let result = try await exportHighResPNG(
            source: source,
            baseWidth: baseWidth,
            sizingMode: .scaleMultiplier(scaleMultiplier),
            documentURL: documentURL
        )
        return result.pngData
    }

    public func exportSVG(source: String, documentURL: URL? = nil) async throws -> Data {
        let result = try await renderSVG(source: source, documentURL: documentURL)
        if let err = result.syntaxError {
            throw PlantUMLServiceError.syntaxError(err)
        }
        return result.svgData
    }

    private func renderPNGBytesAndDPI(
        source: String,
        baseWidth: Int,
        sizingMode: JPEGSizingMode,
        documentURL: URL?
    ) async throws -> (pngData: Data, effectiveDPI: Int) {
        let resolvedBaseWidth: Int
        if baseWidth <= 0 {
            let svgRes = try await renderSVG(source: source, documentURL: documentURL)
            if let err = svgRes.syntaxError {
                throw PlantUMLServiceError.syntaxError(err)
            }
            resolvedBaseWidth = max(1, svgRes.diagramWidth)
        } else {
            resolvedBaseWidth = baseWidth
        }

        let prepared = prepareSourceForHighResExport(
            source: source,
            baseWidth: resolvedBaseWidth,
            sizingMode: sizingMode
        )

        let pngData: Data
        if needsLocalFileIncludePipe(source: prepared.source, documentURL: documentURL), let docURL = documentURL {
            pngData = try await renderViaPipe(
                source: prepared.source,
                formatFlag: "-tpng",
                workingDirectory: docURL.deletingLastPathComponent()
            )
        } else {
            let payload = PlantUMLTranscoder.prepareAndEncode(prepared.source)
            let (data, response) = try await fetchFromPicoWeb(pathPrefix: "/plantuml/png/", encodedPayload: payload.encoded)
            if let errorMsg = response.value(forHTTPHeaderField: "X-PlantUML-Diagram-Error"), !errorMsg.isEmpty {
                let rawLine = response.value(forHTTPHeaderField: "X-PlantUML-Diagram-Error-Line").flatMap(Int.init) ?? 1
                let adjustedLine = max(1, rawLine + payload.leadingTrimmedLines - 1)
                throw PlantUMLServiceError.syntaxError(DiagramSyntaxError(line: adjustedLine, message: errorMsg))
            }
            if response.statusCode >= 400 {
                throw PlantUMLServiceError.syntaxError(
                    DiagramSyntaxError(line: 1, message: "PlantUML syntax error (HTTP \(response.statusCode))")
                )
            }
            pngData = data
        }

        return (pngData, prepared.effectiveDPI)
    }

    // MARK: - High-Res Source Scaling & JPEG Compositing

    private func prepareSourceForHighResExport(
        source: String,
        baseWidth: Int,
        sizingMode: JPEGSizingMode
    ) -> (source: String, effectiveDPI: Int) {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")

        let effectiveDPI: Int
        switch sizingMode {
        case .scaleMultiplier(let mult):
            let clamped = max(1.0, min(8.0, mult))
            effectiveDPI = max(72, min(1200, Int((96.0 * clamped).rounded())))

            lines = lines.compactMap { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let lower = trimmed.lowercased()
                if lower.hasPrefix("skinparam dpi ") {
                    return nil
                }
                if let w = matchFirstInt(trimmed, pattern: #"^scale\s+(\d+)\s+width\b"#) {
                    return "scale \(Int(Double(w) * clamped)) width"
                }
                if let h = matchFirstInt(trimmed, pattern: #"^scale\s+(\d+)\s+height\b"#) {
                    return "scale \(Int(Double(h) * clamped)) height"
                }
                return line
            }

        case .customPixelWidth(let targetWidth):
            let clampedTarget = max(200, min(10000, targetWidth))
            effectiveDPI = max(72, min(1440, Int((96.0 * Double(clampedTarget) / Double(baseWidth)).rounded())))

            lines = lines.compactMap { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let lower = trimmed.lowercased()
                if lower.hasPrefix("skinparam dpi ") {
                    return nil
                }
                if isScaleDirective(trimmed) {
                    return nil
                }
                return line
            }
        }

        if let startIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("@start") }) {
            lines.insert("skinparam dpi \(effectiveDPI)", at: startIdx + 1)
        } else {
            lines = ["@startuml", "skinparam dpi \(effectiveDPI)"] + lines + ["@enduml"]
        }

        return (lines.joined(separator: "\n"), effectiveDPI)
    }

    public static func compositePNGToJPEG(
        pngData: Data,
        quality: Double,
        backgroundColorHex: String,
        dpi: Int
    ) throws -> JPEGExportResult {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw PlantUMLServiceError.exportFailed("Unable to decode rendered PNG raster.")
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0 && height > 0 else {
            throw PlantUMLServiceError.exportFailed("Rendered image has zero dimensions.")
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw PlantUMLServiceError.exportFailed("Unable to allocate RGB bitmap context.")
        }

        let rgb = parseHexRGBStatic(backgroundColorHex) ?? (1.0, 1.0, 1.0)
        ctx.setFillColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let composited = ctx.makeImage() else {
            throw PlantUMLServiceError.exportFailed("Failed to composite opaque RGB image.")
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PlantUMLServiceError.exportFailed("Failed to create JPEG destination encoder.")
        }

        let clampedQuality = min(1.0, max(0.5, quality))
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: clampedQuality,
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi
        ]
        CGImageDestinationAddImage(dest, composited, props as CFDictionary)

        guard CGImageDestinationFinalize(dest) else {
            throw PlantUMLServiceError.exportFailed("JPEG encoder failed to finalize output.")
        }

        return JPEGExportResult(
            jpegData: mutableData as Data,
            pixelWidth: width,
            pixelHeight: height,
            effectiveDPI: dpi
        )
    }

    private static func parseHexRGBStatic(_ hex: String) -> (CGFloat, CGFloat, CGFloat)? {
        guard let normalized = DiagramParamsSyncEngine.normalizeHex(hex) else { return nil }
        let hexDigits = String(normalized.dropFirst())
        guard let val = UInt32(hexDigits, radix: 16) else { return nil }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return (r, g, b)
    }

    // MARK: - PicoWeb Daemon & Pipe Execution

    private func fetchFromPicoWeb(pathPrefix: String, encodedPayload: String) async throws -> (Data, HTTPURLResponse) {
        var lastError: Error?
        for attempt in 0..<2 {
            let port = try await ensureServerRunning()
            guard let url = URL(string: "http://127.0.0.1:\(port)\(pathPrefix)\(encodedPayload)") else {
                throw PlantUMLServiceError.renderFailed("Invalid local PicoWeb URL.")
            }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.cachePolicy = .reloadIgnoringLocalCacheData

            do {
                let (data, response) = try await session.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw PlantUMLServiceError.renderFailed("Unexpected non-HTTP response.")
                }
                return (data, httpResponse)
            } catch {
                lastError = error
                if attempt == 0 {
                    terminateServerImmediately()
                    continue
                }
            }
        }
        throw PlantUMLServiceError.renderFailed(lastError?.localizedDescription ?? "Connection to PlantUML daemon failed.")
    }

    private func ensureServerRunning() async throws -> Int {
        if let proc = serverProcess, proc.isRunning, let port = serverPort {
            return port
        }
        if let existing = launchTask {
            return try await existing.value
        }

        let gen = launchGeneration
        let task = Task<Int, Error> {
            defer { self.clearLaunchTask(forGeneration: gen) }
            return try await self.startServerProcessInternal(generation: gen)
        }
        launchTask = task
        return try await task.value
    }

    private func clearLaunchTask(forGeneration gen: UInt64) {
        if launchGeneration == gen {
            launchTask = nil
        }
    }

    private func startServerProcessInternal(generation gen: UInt64) async throws -> Int {
        guard launchGeneration == gen && !Task.isCancelled else {
            throw PlantUMLServiceError.serverStartupFailed("Render service startup cancelled.")
        }
        processRegistry.terminateSynchronously()
        serverProcess = nil
        serverPort = nil
        let paths = try resolveRuntimePaths()
        let port = try allocateEphemeralPort()

        do {
            try await launchPicoWeb(paths: paths, arguments: [
                "-Djava.awt.headless=true",
                "-DPLANTUML_LIMIT_SIZE=16384",
                "-Xmx1024m",
                "-jar", paths.jarPath,
                "-picoweb:\(port):127.0.0.1"
            ], port: port, generation: gen)
            return port
        } catch {
            if launchGeneration != gen || Task.isCancelled {
                processRegistry.terminateSynchronously()
                throw error
            }
            // Fallback for older PlantUML builds that only accept `-picoweb:<port>`
            processRegistry.terminateSynchronously()
            serverProcess = nil
            serverPort = nil
            let fallbackPort = try allocateEphemeralPort()
            try await launchPicoWeb(paths: paths, arguments: [
                "-Djava.awt.headless=true",
                "-DPLANTUML_LIMIT_SIZE=16384",
                "-Xmx1024m",
                "-jar", paths.jarPath,
                "-picoweb:\(fallbackPort)"
            ], port: fallbackPort, generation: gen)
            return fallbackPort
        }
    }

    private func launchPicoWeb(paths: RuntimePaths, arguments: [String], port: Int, generation gen: UInt64) async throws {
        if launchGeneration != gen || Task.isCancelled {
            throw PlantUMLServiceError.serverStartupFailed("Render service startup cancelled.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: paths.javaPath)
        process.arguments = arguments
        process.environment = buildChildEnvironment(dotPath: paths.dotPath)

        let stderrPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderrPipe

        try process.run()
        guard launchGeneration == gen && !Task.isCancelled else {
            process.terminate()
            throw PlantUMLServiceError.serverStartupFailed("Render service startup cancelled.")
        }
        self.serverProcess = process
        self.serverPort = port
        processRegistry.register(process: process, port: port)

        let deadline = Date().addingTimeInterval(6.0)
        while Date() < deadline {
            if launchGeneration != gen || Task.isCancelled {
                processRegistry.terminateSynchronously()
                self.serverProcess = nil
                self.serverPort = nil
                throw PlantUMLServiceError.serverStartupFailed("Render service startup cancelled.")
            }
            if !process.isRunning {
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8) ?? "Process terminated unexpectedly."
                throw PlantUMLServiceError.serverStartupFailed(errText)
            }
            if isLocalPortReachable(port: port) {
                return
            }
            try await Task.sleep(nanoseconds: 40_000_000)
        }

        throw PlantUMLServiceError.serverStartupFailed("Timed out waiting for PlantUML PicoWeb on port \(port).")
    }

    private func renderViaPipe(source: String, formatFlag: String, workingDirectory: URL) async throws -> Data {
        let paths = try resolveRuntimePaths()
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: paths.javaPath)
                    process.arguments = [
                        "-Djava.awt.headless=true",
                        "-DPLANTUML_LIMIT_SIZE=16384",
                        "-jar", paths.jarPath,
                        formatFlag,
                        "-pipe"
                    ]
                    process.currentDirectoryURL = workingDirectory
                    process.environment = self.buildChildEnvironment(dotPath: paths.dotPath)

                    let inPipe = Pipe()
                    let outPipe = Pipe()
                    let errPipe = Pipe()
                    process.standardInput = inPipe
                    process.standardOutput = outPipe
                    process.standardError = errPipe

                    try process.run()
                    if let inputData = source.data(using: .utf8) {
                        inPipe.fileHandleForWriting.write(inputData)
                    }
                    try inPipe.fileHandleForWriting.close()

                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()

                    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if process.terminationStatus == 200 && !errText.isEmpty {
                        let line = self.matchFirstInt(errText, pattern: #"line\s+(\d+)"#) ?? 1
                        continuation.resume(throwing: PlantUMLServiceError.syntaxError(
                            DiagramSyntaxError(line: max(1, line), message: errText)
                        ))
                        return
                    }

                    if outData.isEmpty && process.terminationStatus != 0 {
                        let msg = errText.isEmpty ? "Pipe render failed." : errText
                        continuation.resume(throwing: PlantUMLServiceError.renderFailed(msg))
                        return
                    }
                    continuation.resume(returning: outData)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Environment & Path Resolution

    private struct RuntimePaths {
        let javaPath: String
        let jarPath: String
        let dotPath: String?
    }

    private func resolveRuntimePaths() throws -> RuntimePaths {
        let fm = FileManager.default

        let javaCandidates = [
            "/opt/homebrew/opt/openjdk/bin/java",
            "/opt/homebrew/bin/java",
            "/usr/local/opt/openjdk/bin/java",
            "/usr/local/bin/java"
        ]

        var resolvedJava = javaCandidates.first(where: { fm.isExecutableFile(atPath: $0) })
        if resolvedJava == nil {
            if let jvmDirs = try? fm.contentsOfDirectory(atPath: "/Library/Java/JavaVirtualMachines") {
                for dir in jvmDirs {
                    let candidate = "/Library/Java/JavaVirtualMachines/\(dir)/Contents/Home/bin/java"
                    if fm.isExecutableFile(atPath: candidate) {
                        resolvedJava = candidate
                        break
                    }
                }
            }
        }
        guard let javaPath = resolvedJava else {
            throw PlantUMLServiceError.missingJavaRuntime
        }

        var jarCandidates: [String] = []
        if let envJar = ProcessInfo.processInfo.environment["PLANTUML_JAR"], !envJar.isEmpty {
            jarCandidates.append(envJar)
        }
        if let bundled = Bundle.main.url(forResource: "plantuml", withExtension: "jar")?.path {
            jarCandidates.append(bundled)
        }
        if let exeArg = CommandLine.arguments.first, !exeArg.isEmpty {
            let siblingResourceJar = URL(fileURLWithPath: exeArg)
                .resolvingSymlinksInPath()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/plantuml.jar")
                .path
            jarCandidates.append(siblingResourceJar)
        }
        jarCandidates.append(contentsOf: [
            "/Applications/Topograph.app/Contents/Resources/plantuml.jar",
            NSHomeDirectory() + "/Applications/Topograph.app/Contents/Resources/plantuml.jar",
            "/opt/homebrew/opt/plantuml/libexec/plantuml.jar",
            "/usr/local/opt/plantuml/libexec/plantuml.jar",
            NSHomeDirectory() + "/.antigravity/extensions/jebbs.plantuml-2.18.1-universal/plantuml.jar"
        ])

        guard let jarPath = jarCandidates.first(where: { fm.fileExists(atPath: $0) }) else {
            throw PlantUMLServiceError.missingPlantUMLJar
        }

        let dotCandidates = [
            "/opt/homebrew/bin/dot",
            "/usr/local/bin/dot",
            "/opt/local/bin/dot"
        ]
        let dotPath = dotCandidates.first(where: { fm.isExecutableFile(atPath: $0) })

        return RuntimePaths(javaPath: javaPath, jarPath: jarPath, dotPath: dotPath)
    }

    nonisolated private func buildChildEnvironment(dotPath: String?) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extraPath = "/opt/homebrew/bin:/opt/homebrew/opt/openjdk/bin:/usr/local/bin:/usr/bin:/bin"
        if let existing = env["PATH"], !existing.isEmpty {
            env["PATH"] = "\(extraPath):\(existing)"
        } else {
            env["PATH"] = extraPath
        }
        if let dotPath {
            env["GRAPHVIZ_DOT"] = dotPath
        }
        return env
    }

    // MARK: - POSIX Socket Utilities

    private func allocateEphemeralPort() throws -> Int {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw PlantUMLServiceError.serverStartupFailed("Unable to allocate TCP socket.")
        }
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            throw PlantUMLServiceError.serverStartupFailed("Unable to bind ephemeral port.")
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &len)
            }
        }
        guard nameRes == 0 else {
            throw PlantUMLServiceError.serverStartupFailed("Unable to read bound port.")
        }
        return Int(UInt16(bigEndian: boundAddr.sin_port))
    }

    private func isLocalPortReachable(port: Int) -> Bool {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let res = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return res == 0
    }

    // MARK: - Parsing Helpers

    private func needsLocalFileIncludePipe(source: String, documentURL: URL?) -> Bool {
        guard documentURL != nil else { return false }
        let lower = source.lowercased()
        return lower.contains("!include ") || lower.contains("!include_many ") || lower.contains("!include_once ")
    }

    private func parseSVGDimensions(_ svg: String) -> (width: Int, height: Int) {
        let w = matchFirstInt(svg, pattern: #"width="(\d+)(?:px)?""#) ?? 0
        let h = matchFirstInt(svg, pattern: #"height="(\d+)(?:px)?""#) ?? 0
        if w > 0 && h > 0 { return (w, h) }

        let pattern = #"viewBox="0\s+0\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)""#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: svg, range: NSRange(svg.startIndex..., in: svg)),
           match.numberOfRanges >= 3,
           let r1 = Range(match.range(at: 1), in: svg),
           let r2 = Range(match.range(at: 2), in: svg),
           let vw = Double(svg[r1]),
           let vh = Double(svg[r2]) {
            return (Int(vw.rounded()), Int(vh.rounded()))
        }
        return (w, h)
    }

    private func isScaleDirective(_ trimmedLine: String) -> Bool {
        let patterns = [
            #"^scale\s+\d+\s+width\b"#,
            #"^scale\s+\d+\s+height\b"#,
            #"^scale\s+\d+\*\d+\b"#,
            #"^scale\s+\d+(?:\.\d+)?\s*$"#,
            #"^scale\s+max\s+"#
        ]
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
               regex.firstMatch(in: trimmedLine, range: NSRange(trimmedLine.startIndex..., in: trimmedLine)) != nil {
                return true
            }
        }
        return false
    }

    nonisolated private func matchFirstInt(_ text: String, pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[range])
    }

    private func parseHexRGB(_ hex: String) -> (CGFloat, CGFloat, CGFloat)? {
        guard let normalized = DiagramParamsSyncEngine.normalizeHex(hex) else { return nil }
        let hexDigits = String(normalized.dropFirst())
        guard let val = UInt32(hexDigits, radix: 16) else { return nil }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return (r, g, b)
    }
}
