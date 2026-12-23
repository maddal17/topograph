import Foundation

public enum OpenAPIToPlantUMLConverter {
    public static func convert(
        specSource: String,
        designCodeTemplateSource: String? = nil,
        includeSmetana: Bool = true
    ) throws -> String {
        let trimmed = specSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "OpenAPIToPlantUML", code: 1, userInfo: [NSLocalizedDescriptionKey: "OpenAPI document is empty."])
        }

        let rootObj: Any?
        if trimmed.hasPrefix("{") {
            let cleaned = JSONDataValidator.stripJSONCommentsAndTrailingCommas(trimmed)
            if let data = cleaned.data(using: .utf8) {
                rootObj = try? JSONSerialization.jsonObject(with: data)
            } else {
                rootObj = nil
            }
        } else {
            rootObj = SimpleYAMLParser.parse(trimmed)
        }

        guard let root = rootObj as? [String: Any] else {
            throw NSError(domain: "OpenAPIToPlantUML", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not parse OpenAPI JSON or YAML document."])
        }

        let info = root["info"] as? [String: Any]
        let title = (info?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "OpenAPI Overview"
        let version = (info?["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let paths = (root["paths"] as? [String: Any]) ?? [:]
        var endpointsByTag: [String: [String]] = [:]
        let httpMethods: Set<String> = ["get", "post", "put", "patch", "delete", "head", "options"]

        for pathKey in paths.keys.sorted() {
            guard let pathItem = paths[pathKey] as? [String: Any] else { continue }
            for methodKey in pathItem.keys.sorted() where httpMethods.contains(methodKey.lowercased()) {
                guard let op = pathItem[methodKey] as? [String: Any] else { continue }
                let tags = (op["tags"] as? [String]) ?? ["General"]
                let tag = tags.first ?? "General"
                let summary = (op["summary"] as? String) ?? (op["operationId"] as? String) ?? ""
                let methodUpper = methodKey.uppercased()
                let entry = summary.isEmpty
                    ? "  \(methodUpper) \(pathKey)"
                    : "  \(methodUpper) \(pathKey) : \(summary)"
                endpointsByTag[tag, default: []].append(entry)
            }
        }

        let schemas: [String: Any] = {
            if let comps = root["components"] as? [String: Any], let s = comps["schemas"] as? [String: Any] {
                return s
            }
            if let defs = root["definitions"] as? [String: Any] {
                return defs
            }
            return [:]
        }()

        var lines: [String] = ["@startuml"]
        if includeSmetana {
            lines.append("' === Design Code Overrides ===")
            lines.append("!pragma layout smetana")
            lines.append("' === End Design Code Overrides ===")
        }
        lines.append("title \(title)\(version.isEmpty ? "" : " (v\(version))")")
        lines.append("")

        if !endpointsByTag.isEmpty {
            lines.append("package \"Endpoints\" {")
            for tag in endpointsByTag.keys.sorted() {
                let alias = sanitizeAlias("ep_\(tag)")
                lines.append("  class \"\(escapeQuoted(tag))\" as \(alias) {")
                for ep in endpointsByTag[tag] ?? [] {
                    lines.append("  \(ep)")
                }
                lines.append("  }")
            }
            lines.append("}")
            lines.append("")
        }

        if !schemas.isEmpty {
            lines.append("package \"Schemas\" {")
            for schemaName in schemas.keys.sorted().prefix(40) {
                let alias = sanitizeAlias("sc_\(schemaName)")
                let schemaDict = schemas[schemaName] as? [String: Any]
                let props = (schemaDict?["properties"] as? [String: Any]) ?? [:]
                let required: Set<String> = {
                    if let arr = schemaDict?["required"] as? [String] {
                        return Set(arr)
                    }
                    if let rawArr = schemaDict?["required"] as? String {
                        let t = rawArr.trimmingCharacters(in: .whitespacesAndNewlines)
                        if t.hasPrefix("[") && t.hasSuffix("]") {
                            let inner = String(t.dropFirst().dropLast())
                            let items = inner.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }.filter { !$0.isEmpty }
                            return Set(items)
                        }
                    }
                    return []
                }()
                lines.append("  class \"\(escapeQuoted(schemaName))\" as \(alias) {")
                for propName in props.keys.sorted().prefix(20) {
                    let propDict = props[propName] as? [String: Any]
                    let typeStr = (propDict?["type"] as? String)
                        ?? (propDict?["$ref"] as? String).map { ($0 as NSString).lastPathComponent }
                        ?? "object"
                    let star = required.contains(propName) ? "* " : ""
                    lines.append("    \(star)\(propName) : \(typeStr)")
                }
                lines.append("  }")
            }
            lines.append("}")
        }

        lines.append("@enduml")
        var output = lines.joined(separator: "\n") + "\n"
        if let tpl = designCodeTemplateSource, !tpl.isEmpty {
            output = DiagramParamsSyncEngine.applyDesignCode(from: tpl, to: output)
        }
        return output
    }

    private static func sanitizeAlias(_ raw: String) -> String {
        let cleaned = raw.map { ch -> Character in
            ch.isLetter || ch.isNumber || ch == "_" ? ch : "_"
        }
        return String(cleaned)
    }

    private static func escapeQuoted(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\"", with: "'")
    }
}
