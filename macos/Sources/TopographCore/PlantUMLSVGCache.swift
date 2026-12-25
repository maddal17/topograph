import CryptoKit
import Foundation

/// Thread-safe hybrid in-memory LRU + disk SVG cache keyed by a SHA-256 content hash
/// combined with the PlantUML runtime version key.
public final class PlantUMLSVGCache: @unchecked Sendable {
    private struct CacheEntry {
        let svg: String
        let byteSize: Int
        var lastAccess: UInt64
    }

    private let lock = NSLock()
    private let diskDirectoryURL: URL?
    private let maxMemoryEntries: Int
    private let maxMemoryBytes: Int
    private let maxDiskFiles: Int
    private let maxDiskBytes: Int

    private var entries: [String: CacheEntry] = [:]
    private var currentMemoryBytes: Int = 0
    private var accessCounter: UInt64 = 0

    public static func defaultDiskDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches", isDirectory: true)
        return caches
            .appendingPathComponent("Topograph", isDirectory: true)
            .appendingPathComponent("svg-cache", isDirectory: true)
    }

    public init(
        diskCacheDirectory: URL? = PlantUMLSVGCache.defaultDiskDirectory(),
        maxMemoryEntries: Int = 150,
        maxMemoryBytes: Int = 32 * 1024 * 1024,
        maxDiskFiles: Int = 300,
        maxDiskBytes: Int = 50 * 1024 * 1024
    ) {
        self.diskDirectoryURL = diskCacheDirectory
        self.maxMemoryEntries = max(1, maxMemoryEntries)
        self.maxMemoryBytes = max(1024, maxMemoryBytes)
        self.maxDiskFiles = max(0, maxDiskFiles)
        self.maxDiskBytes = max(0, maxDiskBytes)
    }

    public func cacheKey(versionKey: String, source: String) -> String {
        let combined = "\(versionKey)|\(source)"
        let digest = SHA256.hash(data: Data(combined.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func lookup(key: String) -> String? {
        lock.lock()
        if var existing = entries[key] {
            accessCounter &+= 1
            existing.lastAccess = accessCounter
            entries[key] = existing
            let svg = existing.svg
            lock.unlock()
            return svg
        }
        lock.unlock()

        guard let diskURL = diskFileURL(for: key),
              let data = try? Data(contentsOf: diskURL),
              let svg = String(data: data, encoding: .utf8),
              svg.contains("<svg") else {
            return nil
        }

        // Touch mtime for disk LRU ordering
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: diskURL.path)

        lock.lock()
        storeInMemoryUnlocked(key: key, svg: svg, byteSize: data.count)
        lock.unlock()
        return svg
    }

    public func store(key: String, svg: String) {
        guard svg.contains("<svg") else { return }
        let data = Data(svg.utf8)

        lock.lock()
        storeInMemoryUnlocked(key: key, svg: svg, byteSize: data.count)
        lock.unlock()

        guard let dir = diskDirectoryURL, maxDiskFiles > 0, maxDiskBytes > 0, data.count <= maxDiskBytes else {
            return
        }
        let diskURL = dir.appendingPathComponent("\(key).svg", isDirectory: false)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: diskURL, options: .atomic)
            self.pruneDiskIfNeeded(in: dir)
        }
    }

    public func clear() {
        lock.lock()
        entries.removeAll()
        currentMemoryBytes = 0
        lock.unlock()

        if let dir = diskDirectoryURL {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    private func diskFileURL(for key: String) -> URL? {
        diskDirectoryURL?.appendingPathComponent("\(key).svg", isDirectory: false)
    }

    private func storeInMemoryUnlocked(key: String, svg: String, byteSize: Int) {
        guard byteSize <= maxMemoryBytes else { return }
        if let prev = entries[key] {
            currentMemoryBytes -= prev.byteSize
        }
        accessCounter &+= 1
        entries[key] = CacheEntry(svg: svg, byteSize: byteSize, lastAccess: accessCounter)
        currentMemoryBytes += byteSize

        while entries.count > maxMemoryEntries || currentMemoryBytes > maxMemoryBytes {
            guard let lruKey = entries.min(by: { $0.value.lastAccess < $1.value.lastAccess })?.key,
                  let evicted = entries.removeValue(forKey: lruKey) else {
                break
            }
            currentMemoryBytes -= evicted.byteSize
        }
    }

    private func pruneDiskIfNeeded(in dir: URL) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        struct FileMeta {
            let url: URL
            let mtime: Date
            let size: Int
        }
        var items: [FileMeta] = []
        var totalSize = 0
        for url in urls where url.pathExtension == "svg" {
            let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let mtime = vals?.contentModificationDate ?? .distantPast
            let size = vals?.fileSize ?? 0
            items.append(FileMeta(url: url, mtime: mtime, size: size))
            totalSize += size
        }

        if items.count <= maxDiskFiles && totalSize <= maxDiskBytes {
            return
        }

        items.sort { $0.mtime < $1.mtime }
        var remainingCount = items.count
        for item in items {
            if remainingCount <= maxDiskFiles && totalSize <= maxDiskBytes {
                break
            }
            try? fm.removeItem(at: item.url)
            remainingCount -= 1
            totalSize -= item.size
        }
    }
}
