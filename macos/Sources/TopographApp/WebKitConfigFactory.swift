import AppKit
import WebKit

/// Shared non-persistent WebKit configuration factory for all offline local preview panes.
/// Avoids mapping Safari SafeBrowsing / persistent cache databases into every preview process.
@MainActor
enum TopographWebKit {
    static let nonPersistentDataStore: WKWebsiteDataStore = .nonPersistent()

    static func makeConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = nonPersistentDataStore
        config.suppressesIncrementalRendering = false
        return config
    }
}
