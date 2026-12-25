import CoreServices
import Darwin
import Foundation
import TopographCore

private final class FSEventCallbackBox: @unchecked Sendable {
    weak var owner: WorkspaceFileWatcher?

    init(owner: WorkspaceFileWatcher) {
        self.owner = owner
    }
}

private func topographFSEventCallback(
    _ streamRef: ConstFSEventStreamRef,
    _ clientCallBackInfo: UnsafeMutableRawPointer?,
    _ numEvents: Int,
    _ eventPaths: UnsafeMutableRawPointer,
    _ eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    _ eventIds: UnsafePointer<FSEventStreamEventId>
) {
    guard let info = clientCallBackInfo else { return }
    let box = Unmanaged<FSEventCallbackBox>.fromOpaque(info).takeUnretainedValue()
    guard let cfPaths = unsafeBitCast(eventPaths, to: CFArray.self) as? [String] else { return }
    let count = min(numEvents, cfPaths.count)
    var items: [(path: String, flags: FSEventStreamEventFlags)] = []
    items.reserveCapacity(count)
    for i in 0..<count {
        items.append((cfPaths[i], eventFlags[i]))
    }
    Task { @MainActor [weak box] in
        box?.owner?.handleFSEvents(items)
    }
}

private final class FSEventStreamHolder: @unchecked Sendable {
    private var stream: FSEventStreamRef?

    func replace(with newStream: FSEventStreamRef?) {
        stopAndRelease()
        stream = newStream
    }

    func stopAndRelease() {
        guard let s = stream else { return }
        stream = nil
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
    }

    deinit {
        stopAndRelease()
    }
}

/// Zero-polling recursive `FSEvents` watcher for workspace folders (including nested subfolders)
/// with a lightweight `DispatchSource` fallback when viewing a standalone file outside a folder.
@MainActor
public final class WorkspaceFileWatcher {
    private let streamHolder = FSEventStreamHolder()
    private var dirWatchSource: DispatchSourceFileSystemObject?
    private var debounceTreeTask: Task<Void, Never>?
    private var debounceGitTask: Task<Void, Never>?

    private var trackedFilePath: String?
    private var trackedSecondaryFilePath: String?
    private var trackedLensPath: String?
    private var trackedReviewsPath: String?
    private var lastFileMTime: Date?
    private var lastFileSize: UInt64?
    private var lastSecondaryFileMTime: Date?
    private var lastSecondaryFileSize: UInt64?
    private var lastReviewsMTime: Date?
    private var lastLensMTime: Date?
    private var trackedWorkspaceURL: URL?

    public var onActiveFileChangedExternally: ((URL) -> Void)?
    public var onSecondaryFileChangedExternally: ((URL) -> Void)?
    public var onReviewsChangedExternally: (() -> Void)?
    public var onLensSidecarChangedExternally: (() -> Void)?
    public var onWorkspaceTreeChangedExternally: (() -> Void)?
    public var onGitMetadataChangedExternally: (() -> Void)?

    public init() {}

    deinit {
        streamHolder.stopAndRelease()
        dirWatchSource?.cancel()
    }

    public func updateTargets(activeFileURL: URL?, secondaryFileURL: URL? = nil, workspaceURL: URL?) {
        let newPath = activeFileURL?.resolvingSymlinksInPath().standardizedFileURL.path
        let fileChanged = newPath != trackedFilePath
        if fileChanged {
            trackedFilePath = newPath
            if let activeFileURL {
                let meta = Self.fileMeta(at: activeFileURL)
                lastFileMTime = meta.mtime
                lastFileSize = meta.size
                let lensURL = DiagramLensStore.sidecarURL(for: activeFileURL).resolvingSymlinksInPath().standardizedFileURL
                trackedLensPath = lensURL.path
                lastLensMTime = Self.fileMeta(at: lensURL).mtime
            } else {
                lastFileMTime = nil
                lastFileSize = nil
                trackedLensPath = nil
                lastLensMTime = nil
            }
        }

        let newSecondaryPath = secondaryFileURL?.resolvingSymlinksInPath().standardizedFileURL.path
        if newSecondaryPath != trackedSecondaryFilePath {
            trackedSecondaryFilePath = newSecondaryPath
            if let secondaryFileURL {
                let meta = Self.fileMeta(at: secondaryFileURL)
                lastSecondaryFileMTime = meta.mtime
                lastSecondaryFileSize = meta.size
            } else {
                lastSecondaryFileMTime = nil
                lastSecondaryFileSize = nil
            }
        }

        let newWS = workspaceURL?.resolvingSymlinksInPath().standardizedFileURL
        let wsChanged = newWS?.path != trackedWorkspaceURL?.path
        if wsChanged {
            trackedWorkspaceURL = newWS
            if let ws = newWS {
                let revURL = ReviewAnnotationStore(workspaceURL: ws).storageURL.resolvingSymlinksInPath().standardizedFileURL
                trackedReviewsPath = revURL.path
                lastReviewsMTime = Self.fileMeta(at: revURL).mtime
            } else {
                trackedReviewsPath = nil
                lastReviewsMTime = nil
            }
        }

        if wsChanged || (trackedWorkspaceURL == nil && fileChanged) {
            restartWatcher()
        }
    }

    public func acknowledgeActiveFileOnDisk(_ url: URL) {
        let std = url.resolvingSymlinksInPath().standardizedFileURL
        let meta = Self.fileMeta(at: std)
        trackedFilePath = std.path
        lastFileMTime = meta.mtime
        lastFileSize = meta.size
    }

    public func acknowledgeSecondaryFileOnDisk(_ url: URL) {
        let std = url.resolvingSymlinksInPath().standardizedFileURL
        let meta = Self.fileMeta(at: std)
        trackedSecondaryFilePath = std.path
        lastSecondaryFileMTime = meta.mtime
        lastSecondaryFileSize = meta.size
    }

    public func acknowledgeReviewsOnDisk(workspaceURL: URL) {
        let revURL = ReviewAnnotationStore(workspaceURL: workspaceURL).storageURL.resolvingSymlinksInPath().standardizedFileURL
        trackedReviewsPath = revURL.path
        lastReviewsMTime = Self.fileMeta(at: revURL).mtime
    }

    public func start() {
        restartWatcher()
    }

    public func stop() {
        debounceTreeTask?.cancel()
        debounceTreeTask = nil
        debounceGitTask?.cancel()
        debounceGitTask = nil
        streamHolder.stopAndRelease()
        dirWatchSource?.cancel()
        dirWatchSource = nil
    }

    private func restartWatcher() {
        stop()
        if let ws = trackedWorkspaceURL {
            startFSEvents(rootURL: ws)
        } else if let filePath = trackedFilePath {
            let parentDir = URL(fileURLWithPath: filePath).deletingLastPathComponent()
            startSingleDirectoryWatch(dirURL: parentDir)
        }
    }

    private func startFSEvents(rootURL: URL) {
        let pathsToWatch = [rootURL.path] as CFArray
        let box = FSEventCallbackBox(owner: self)
        let boxPtr = Unmanaged.passRetained(box).toOpaque()

        var context = FSEventStreamContext(
            version: 0,
            info: boxPtr,
            retain: { ptr in
                guard let ptr else { return nil }
                _ = Unmanaged<FSEventCallbackBox>.fromOpaque(ptr).retain()
                return ptr
            },
            release: { ptr in
                guard let ptr else { return }
                Unmanaged<FSEventCallbackBox>.fromOpaque(ptr).release()
            },
            copyDescription: nil
        )

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagNoDefer
            | kFSEventStreamCreateFlagUseCFTypes
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            topographFSEventCallback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.35,
            flags
        ) else {
            Unmanaged<FSEventCallbackBox>.fromOpaque(boxPtr).release()
            return
        }

        // Balance initial retain (FSEventStreamCreate calls context.retain).
        Unmanaged<FSEventCallbackBox>.fromOpaque(boxPtr).release()

        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        if FSEventStreamStart(stream) {
            streamHolder.replace(with: stream)
        } else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    private func startSingleDirectoryWatch(dirURL: URL) {
        let fd = Darwin.open(dirURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend],
            queue: DispatchQueue.main
        )
        source.setEventHandler { [weak self] in
            self?.checkSingleFiles()
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        dirWatchSource = source
        source.resume()
    }

    fileprivate func handleFSEvents(_ events: [(path: String, flags: FSEventStreamEventFlags)]) {
        var sawTreeChange = false
        var sawGitMetaChange = false
        var checkActiveFile = false
        var checkSecondaryFile = false
        var checkLens = false
        var checkReviews = false

        let structuralMask = FSEventStreamEventFlags(
            kFSEventStreamEventFlagItemCreated
            | kFSEventStreamEventFlagItemRemoved
            | kFSEventStreamEventFlagItemRenamed
        )

        let trackedParentDir = trackedFilePath.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
        let trackedSecondaryParentDir = trackedSecondaryFilePath.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }

        for ev in events {
            let p = URL(fileURLWithPath: ev.path).resolvingSymlinksInPath().standardizedFileURL.path
            if p.hasSuffix("/.DS_Store") || p.contains("/.git/objects/") || p.contains("/.git/logs/") {
                continue
            }

            if p.contains("/.git/") {
                if p.hasSuffix("/.git/HEAD")
                    || p.hasSuffix("/.git/index")
                    || p.hasSuffix("/.git/packed-refs")
                    || p.contains("/.git/refs/heads") {
                    sawGitMetaChange = true
                }
                continue
            }

            if let trackedReviewsPath, p == trackedReviewsPath {
                checkReviews = true
                continue
            }
            if let trackedLensPath, p == trackedLensPath {
                checkLens = true
            }
            if let trackedFilePath, p == trackedFilePath || ((ev.flags & structuralMask) != 0 && p == trackedParentDir) {
                checkActiveFile = true
            }
            if let trackedSecondaryFilePath, p == trackedSecondaryFilePath || ((ev.flags & structuralMask) != 0 && p == trackedSecondaryParentDir) {
                checkSecondaryFile = true
            }
            if (ev.flags & structuralMask) != 0 {
                sawTreeChange = true
            }
        }

        if checkActiveFile || checkSecondaryFile || checkLens || checkReviews {
            checkSingleFiles(
                checkActive: checkActiveFile,
                checkSecondary: checkSecondaryFile,
                checkLens: checkLens,
                checkReviews: checkReviews
            )
        }
        if sawTreeChange {
            debounceTreeTask?.cancel()
            debounceTreeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled, let self else { return }
                self.onWorkspaceTreeChangedExternally?()
            }
        }
        if sawGitMetaChange {
            debounceGitTask?.cancel()
            debounceGitTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled, let self else { return }
                self.onGitMetadataChangedExternally?()
            }
        }
    }

    private func checkSingleFiles(checkActive: Bool = true, checkSecondary: Bool = true, checkLens: Bool = true, checkReviews: Bool = true) {
        if checkActive, let path = trackedFilePath {
            let fileURL = URL(fileURLWithPath: path)
            let meta = Self.fileMeta(at: fileURL)
            if let mtime = meta.mtime, (mtime != lastFileMTime || meta.size != lastFileSize) {
                lastFileMTime = mtime
                lastFileSize = meta.size
                onActiveFileChangedExternally?(fileURL)
            }
        }
        if checkSecondary, let path = trackedSecondaryFilePath {
            let fileURL = URL(fileURLWithPath: path)
            let meta = Self.fileMeta(at: fileURL)
            if let mtime = meta.mtime, (mtime != lastSecondaryFileMTime || meta.size != lastSecondaryFileSize) {
                lastSecondaryFileMTime = mtime
                lastSecondaryFileSize = meta.size
                onSecondaryFileChangedExternally?(fileURL)
            }
        }
        if checkLens, let lensPath = trackedLensPath {
            let lensMTime = Self.fileMeta(at: URL(fileURLWithPath: lensPath)).mtime
            if lensMTime != lastLensMTime {
                lastLensMTime = lensMTime
                onLensSidecarChangedExternally?()
            }
        }
        if checkReviews, let revPath = trackedReviewsPath {
            let revMTime = Self.fileMeta(at: URL(fileURLWithPath: revPath)).mtime
            if revMTime != lastReviewsMTime {
                lastReviewsMTime = revMTime
                onReviewsChangedExternally?()
            }
        }
    }

    private static func fileMeta(at url: URL) -> (mtime: Date?, size: UInt64?) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return (nil, nil)
        }
        return (attrs[.modificationDate] as? Date, attrs[.size] as? UInt64)
    }
}
