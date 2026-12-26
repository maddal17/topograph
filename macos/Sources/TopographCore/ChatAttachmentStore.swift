import Foundation

/// Stores pasted, dropped, or picked chat image attachments locally under Application Support
/// (`~/Library/Application Support/Topograph/chat_attachments/<chatID>/<uuid>.<ext>`).
/// Never writes inside user Git repositories.
public final class ChatAttachmentStore: @unchecked Sendable {
    public static let shared = ChatAttachmentStore()

    public let rootDirectoryURL: URL

    public init(rootDirectoryURL: URL? = nil) {
        if let rootDirectoryURL {
            self.rootDirectoryURL = rootDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.rootDirectoryURL = appSupport
                .appendingPathComponent("Topograph", isDirectory: true)
                .appendingPathComponent("chat_attachments", isDirectory: true)
        }
    }

    public func chatDirectoryURL(forChatID chatID: String) -> URL {
        let safeID = sanitize(chatID)
        return rootDirectoryURL.appendingPathComponent(safeID, isDirectory: true)
    }

    public func saveImageData(_ data: Data, preferredExtension: String = "png", chatID: String) throws -> URL {
        let dir = chatDirectoryURL(forChatID: chatID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = sanitizeExtension(preferredExtension)
        let dest = dir.appendingPathComponent("\(UUID().uuidString.lowercased()).\(ext)", isDirectory: false)
        try data.write(to: dest, options: .atomic)
        return dest
    }

    public func copyImageFile(from sourceURL: URL, chatID: String) throws -> URL {
        let dir = chatDirectoryURL(forChatID: chatID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let rawExt = sourceURL.pathExtension.isEmpty ? "png" : sourceURL.pathExtension
        let ext = sanitizeExtension(rawExt)
        let dest = dir.appendingPathComponent("\(UUID().uuidString.lowercased()).\(ext)", isDirectory: false)
        try FileManager.default.copyItem(at: sourceURL, to: dest)
        return dest
    }

    public func deleteAttachments(forChatID chatID: String) {
        let dir = chatDirectoryURL(forChatID: chatID)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    private func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let s = String(cleaned)
        return s.isEmpty ? "default" : s
    }

    private func sanitizeExtension(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let valid: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "tiff", "tif", "bmp"]
        if valid.contains(lower) { return lower }
        return "png"
    }
}
