import Foundation
import TopographCore

@MainActor
public final class WorkspaceFileWatcher {
    private var timer: Timer?
    private var trackedFilePath: String?
    private var lastFileMTime: Date?
    private var lastFileSize: UInt64?
    private var lastReviewsMTime: Date?
    private var lastLensMTime: Date?

    public var onActiveFileChangedExternally: ((URL) -> Void)?
    public var onReviewsChangedExternally: (() -> Void)?
    public var onLensSidecarChangedExternally: (() -> Void)?

    private var trackedWorkspaceURL: URL?

    public init() {}

    public func updateTargets(activeFileURL: URL?, workspaceURL: URL?) {
        let newPath = activeFileURL?.standardizedFileURL.path
        if newPath != trackedFilePath {
            trackedFilePath = newPath
            if let activeFileURL {
                let meta = Self.fileMeta(at: activeFileURL)
                lastFileMTime = meta.mtime
                lastFileSize = meta.size
                lastLensMTime = Self.fileMeta(at: DiagramLensStore.sidecarURL(for: activeFileURL)).mtime
            } else {
                lastFileMTime = nil
                lastFileSize = nil
                lastLensMTime = nil
            }
        }
        if workspaceURL?.standardizedFileURL.path != trackedWorkspaceURL?.standardizedFileURL.path {
            trackedWorkspaceURL = workspaceURL?.standardizedFileURL
            if let ws = trackedWorkspaceURL {
                lastReviewsMTime = Self.fileMeta(at: ReviewAnnotationStore(workspaceURL: ws).storageURL).mtime
            } else {
                lastReviewsMTime = nil
            }
        }
    }

    public func acknowledgeActiveFileOnDisk(_ url: URL) {
        let meta = Self.fileMeta(at: url)
        trackedFilePath = url.standardizedFileURL.path
        lastFileMTime = meta.mtime
        lastFileSize = meta.size
    }

    public func acknowledgeReviewsOnDisk(workspaceURL: URL) {
        lastReviewsMTime = Self.fileMeta(at: ReviewAnnotationStore(workspaceURL: workspaceURL).storageURL).mtime
    }

    public func start() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.poll()
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        if let path = trackedFilePath {
            let fileURL = URL(fileURLWithPath: path)
            let meta = Self.fileMeta(at: fileURL)
            if let mtime = meta.mtime, (mtime != lastFileMTime || meta.size != lastFileSize) {
                lastFileMTime = mtime
                lastFileSize = meta.size
                onActiveFileChangedExternally?(fileURL)
            }
            let lensMTime = Self.fileMeta(at: DiagramLensStore.sidecarURL(for: fileURL)).mtime
            if lensMTime != lastLensMTime {
                lastLensMTime = lensMTime
                onLensSidecarChangedExternally?()
            }
        }

        if let ws = trackedWorkspaceURL {
            let revMTime = Self.fileMeta(at: ReviewAnnotationStore(workspaceURL: ws).storageURL).mtime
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
