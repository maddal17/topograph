import Foundation

public enum TopographDeepLink: Sendable, Equatable {
    case open(
        path: String?,
        workspace: String?,
        line: Int?,
        mode: String?,
        lensID: String?
    )
    case session(id: String, workspace: String?)
    case focus(
        workspace: String?,
        path: String?,
        agent: String?,
        summary: String?
    )

    public static let scheme = "topograph"

    public func makeURL() -> URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        var items: [URLQueryItem] = []

        switch self {
        case .open(let path, let workspace, let line, let mode, let lensID):
            components.host = "open"
            if let path, !path.isEmpty { items.append(URLQueryItem(name: "path", value: path)) }
            if let workspace, !workspace.isEmpty { items.append(URLQueryItem(name: "workspace", value: workspace)) }
            if let line, line > 0 { items.append(URLQueryItem(name: "line", value: String(line))) }
            if let mode, !mode.isEmpty { items.append(URLQueryItem(name: "mode", value: mode)) }
            if let lensID, !lensID.isEmpty { items.append(URLQueryItem(name: "lens", value: lensID)) }

        case .session(let id, let workspace):
            components.host = "session"
            items.append(URLQueryItem(name: "id", value: id))
            if let workspace, !workspace.isEmpty { items.append(URLQueryItem(name: "workspace", value: workspace)) }

        case .focus(let workspace, let path, let agent, let summary):
            components.host = "focus"
            if let workspace, !workspace.isEmpty { items.append(URLQueryItem(name: "workspace", value: workspace)) }
            if let path, !path.isEmpty { items.append(URLQueryItem(name: "path", value: path)) }
            if let agent, !agent.isEmpty { items.append(URLQueryItem(name: "agent", value: agent)) }
            if let summary, !summary.isEmpty { items.append(URLQueryItem(name: "summary", value: summary)) }
        }

        if !items.isEmpty {
            components.queryItems = items
        }
        return components.url
    }

    public static func parse(_ url: URL) -> TopographDeepLink? {
        guard url.scheme?.lowercased() == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let action = (components.host ?? "").lowercased()
        let queryList = components.queryItems ?? []
        var q: [String: String] = [:]
        for item in queryList {
            if let value = item.value {
                q[item.name.lowercased()] = value
            }
        }

        switch action {
        case "open":
            let lineVal = q["line"].flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
            return .open(
                path: q["path"],
                workspace: q["workspace"],
                line: lineVal,
                mode: q["mode"],
                lensID: q["lens"]
            )
        case "session":
            guard let id = q["id"], !id.isEmpty else { return nil }
            return .session(id: id, workspace: q["workspace"])
        case "focus":
            return .focus(
                workspace: q["workspace"],
                path: q["path"],
                agent: q["agent"],
                summary: q["summary"]
            )
        default:
            return nil
        }
    }
}

public struct TopographAgentEvent: Codable, Sendable, Equatable {
    public let action: String
    public let workspacePath: String?
    public let filePath: String?
    public let line: Int?
    public let mode: String?
    public let lensID: String?
    public let sessionID: String?
    public let agent: String?
    public let summary: String?
    public let timestamp: Double

    public init(
        action: String,
        workspacePath: String? = nil,
        filePath: String? = nil,
        line: Int? = nil,
        mode: String? = nil,
        lensID: String? = nil,
        sessionID: String? = nil,
        agent: String? = nil,
        summary: String? = nil,
        timestamp: Double = Date().timeIntervalSince1970
    ) {
        self.action = action
        self.workspacePath = workspacePath
        self.filePath = filePath
        self.line = line
        self.mode = mode
        self.lensID = lensID
        self.sessionID = sessionID
        self.agent = agent
        self.summary = summary
        self.timestamp = timestamp
    }
}

public enum TopographAppBridge {
    public static let notificationName = Notification.Name("com.topograph.app.agentEvent")

    /// Posts a non-blocking cross-process notification to any running Topograph.app instance.
    public static func post(_ event: TopographAgentEvent) {
        guard let data = try? JSONEncoder().encode(event),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        DistributedNotificationCenter.default().postNotificationName(
            notificationName,
            object: json,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    public static func decode(from notification: Notification) -> TopographAgentEvent? {
        guard let json = notification.object as? String,
              let data = json.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(TopographAgentEvent.self, from: data)
    }
}
