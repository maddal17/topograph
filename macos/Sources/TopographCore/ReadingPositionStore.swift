import Foundation

public struct ReadingPositionEntry: Codable, Sendable, Equatable {
    public var scrollY: Double
    public var scrollRatio: Double
    public var codeLine: Int?
    public var updatedAt: Double

    public init(scrollY: Double = 0, scrollRatio: Double = 0, codeLine: Int? = nil, updatedAt: Double = Date().timeIntervalSince1970) {
        self.scrollY = scrollY
        self.scrollRatio = scrollRatio
        self.codeLine = codeLine
        self.updatedAt = updatedAt
    }
}

/// Persists per-file reading positions (Markdown scroll offset & ratio, code line) across
/// document closes and app restarts with debounced atomic writes and a 500-entry LRU cap.
public final class ReadingPositionStore: @unchecked Sendable {
    public static let shared = ReadingPositionStore()
    public static let maxEntries = 500

    private let storageURL: URL
    private let lock = NSLock()
    private var entries: [String: ReadingPositionEntry] = [:]
    private var loaded = false
    private var dirty = false
    private var pendingWriteWorkItem: DispatchWorkItem?
    private let writeQueue = DispatchQueue(label: "com.topograph.reading-positions", qos: .utility)

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.storageURL = appSupport
                .appendingPathComponent("Topograph", isDirectory: true)
                .appendingPathComponent("reading-positions.json", isDirectory: false)
        }
    }

    public func position(forCanonicalPath path: String) -> ReadingPositionEntry? {
        let key = normalize(path)
        guard !key.isEmpty else { return nil }
        lock.lock()
        ensureLoadedLocked()
        let entry = entries[key]
        lock.unlock()
        return entry
    }

    public func savePosition(
        forCanonicalPath path: String,
        scrollY: Double? = nil,
        scrollRatio: Double? = nil,
        codeLine: Int? = nil
    ) {
        let key = normalize(path)
        guard !key.isEmpty else { return }

        lock.lock()
        ensureLoadedLocked()
        var entry = entries[key] ?? ReadingPositionEntry()
        if let scrollY {
            entry.scrollY = max(0, scrollY)
        }
        if let scrollRatio {
            entry.scrollRatio = min(1, max(0, scrollRatio))
        }
        if let codeLine, codeLine > 0 {
            entry.codeLine = codeLine
        }
        entry.updatedAt = Date().timeIntervalSince1970
        entries[key] = entry
        trimIfNeededLocked()
        dirty = true
        scheduleFlushLocked()
        lock.unlock()
    }

    public func clearPosition(forCanonicalPath path: String) {
        let key = normalize(path)
        guard !key.isEmpty else { return }
        lock.lock()
        ensureLoadedLocked()
        if entries.removeValue(forKey: key) != nil {
            dirty = true
            scheduleFlushLocked()
        }
        lock.unlock()
    }

    public func flushNow() {
        lock.lock()
        pendingWriteWorkItem?.cancel()
        pendingWriteWorkItem = nil
        guard dirty else {
            lock.unlock()
            return
        }
        let snapshot = entries
        let targetURL = storageURL
        dirty = false
        lock.unlock()
        Self.writeToDisk(snapshot, url: targetURL)
    }

    private func normalize(_ path: String) -> String {
        path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func ensureLoadedLocked() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([String: ReadingPositionEntry].self, from: data) else {
            entries = [:]
            return
        }
        entries = decoded
    }

    private func trimIfNeededLocked() {
        guard entries.count > Self.maxEntries else { return }
        let sortedKeys = entries.sorted { $0.value.updatedAt > $1.value.updatedAt }
            .prefix(Self.maxEntries)
            .map(\.key)
        let keep = Set(sortedKeys)
        entries = entries.filter { keep.contains($0.key) }
    }

    private func scheduleFlushLocked() {
        pendingWriteWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.flushNow()
        }
        pendingWriteWorkItem = item
        writeQueue.asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    private static func writeToDisk(_ entries: [String: ReadingPositionEntry], url: URL) {
        do {
            let parent = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(entries)
            try data.write(to: url, options: .atomic)
        } catch {
            // Non-fatal persistence failure; in-memory state remains valid.
        }
    }
}
