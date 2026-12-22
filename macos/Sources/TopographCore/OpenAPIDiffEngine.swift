import Foundation

public enum OpenAPIDiffEngine {
    private static let httpMethods = ["get", "post", "put", "patch", "delete", "head", "options"]

    public static func diff(baseSource: String, targetSource: String) -> DiagramDiffReport {
        let baseDict = parseSpecObject(baseSource)
        let targetDict = parseSpecObject(targetSource)

        guard let base = baseDict, let target = targetDict else {
            var warnings: [String] = []
            if baseDict == nil { warnings.append("Could not parse Base OpenAPI document.") }
            if targetDict == nil { warnings.append("Could not parse Target OpenAPI document.") }
            return DiagramDiffReport(
                format: .swagger,
                strategy: .openApiDiff,
                counts: DiagramDiffCounts(added: 0, removed: 0, modified: 0, moved: 0, unchanged: 0),
                items: [],
                warnings: warnings
            )
        }

        var items: [DiagramDiffItem] = []
        var added = 0
        var removed = 0
        var modified = 0
        var unchanged = 0
        var breakingCount = 0

        // 1. Compare Paths & Operations
        let basePaths = (base["paths"] as? [String: Any]) ?? [:]
        let targetPaths = (target["paths"] as? [String: Any]) ?? [:]
        let allPaths = Set(basePaths.keys).union(targetPaths.keys).sorted()

        for path in allPaths {
            let bPathObj = basePaths[path] as? [String: Any]
            let tPathObj = targetPaths[path] as? [String: Any]

            let bMethods = httpMethods.filter { bPathObj?[$0] is [String: Any] }
            let tMethods = httpMethods.filter { tPathObj?[$0] is [String: Any] }
            let allMethods = Set(bMethods).union(tMethods).sorted()

            for method in allMethods {
                let opLabel = "\(method.uppercased()) \(path)"
                let bOp = bPathObj?[method] as? [String: Any]
                let tOp = tPathObj?[method] as? [String: Any]

                if tOp != nil && bOp == nil {
                    added += 1
                    items.append(DiagramDiffItem(
                        id: "ep:add:\(method):\(path)",
                        kind: .added,
                        elementType: "NON-BREAKING • Endpoint",
                        label: opLabel,
                        summary: "New endpoint added",
                        targetLine: approxLine(for: path, in: targetSource)
                    ))
                    continue
                }
                if bOp != nil && tOp == nil {
                    removed += 1
                    breakingCount += 1
                    items.append(DiagramDiffItem(
                        id: "ep:rm:\(method):\(path)",
                        kind: .removed,
                        elementType: "BREAKING • Endpoint",
                        label: opLabel,
                        summary: "Endpoint removed",
                        baseLine: approxLine(for: path, in: baseSource)
                    ))
                    continue
                }
                guard let bOp, let tOp else { continue }
                var opChanged = false

                // Compare parameters
                let bParams = extractParamsMap(bOp)
                let tParams = extractParamsMap(tOp)
                for pKey in Set(bParams.keys).union(tParams.keys).sorted() {
                    let bp = bParams[pKey]
                    let tp = tParams[pKey]
                    if let tp, bp == nil {
                        opChanged = true
                        let isReq = (tp["required"] as? Bool) == true
                        if isReq {
                            breakingCount += 1
                            added += 1
                            items.append(DiagramDiffItem(
                                id: "param:add:\(method):\(path):\(pKey)",
                                kind: .added,
                                elementType: "BREAKING • Parameter",
                                label: "\(opLabel) → \(pKey)",
                                summary: "New required parameter",
                                targetLine: approxLine(for: path, in: targetSource)
                            ))
                        } else {
                            added += 1
                            items.append(DiagramDiffItem(
                                id: "param:add:\(method):\(path):\(pKey)",
                                kind: .added,
                                elementType: "NON-BREAKING • Parameter",
                                label: "\(opLabel) → \(pKey)",
                                summary: "Optional parameter added",
                                targetLine: approxLine(for: path, in: targetSource)
                            ))
                        }
                    } else if bp != nil && tp == nil {
                        opChanged = true
                        removed += 1
                        breakingCount += 1
                        items.append(DiagramDiffItem(
                            id: "param:rm:\(method):\(path):\(pKey)",
                            kind: .removed,
                            elementType: "BREAKING • Parameter",
                            label: "\(opLabel) → \(pKey)",
                            summary: "Parameter removed",
                            baseLine: approxLine(for: path, in: baseSource)
                        ))
                    } else if let bp, let tp {
                        let bReq = (bp["required"] as? Bool) == true
                        let tReq = (tp["required"] as? Bool) == true
                        let bType = paramTypeString(bp)
                        let tType = paramTypeString(tp)
                        var pDiffs: [DiagramPropertyDiff] = []
                        var isBreaking = false
                        if bReq != tReq {
                            pDiffs.append(DiagramPropertyDiff(field: "required", beforeValue: "\(bReq)", afterValue: "\(tReq)"))
                            if !bReq && tReq { isBreaking = true }
                        }
                        if bType != tType {
                            pDiffs.append(DiagramPropertyDiff(field: "type", beforeValue: bType, afterValue: tType))
                            isBreaking = true
                        }
                        if !pDiffs.isEmpty {
                            opChanged = true
                            modified += 1
                            if isBreaking { breakingCount += 1 }
                            items.append(DiagramDiffItem(
                                id: "param:mod:\(method):\(path):\(pKey)",
                                kind: .modified,
                                elementType: "\(isBreaking ? "BREAKING" : "NON-BREAKING") • Parameter",
                                label: "\(opLabel) → \(pKey)",
                                summary: pDiffs.map(\.field).joined(separator: ", ") + " changed",
                                propertyDiffs: pDiffs,
                                baseLine: approxLine(for: path, in: baseSource),
                                targetLine: approxLine(for: path, in: targetSource)
                            ))
                        }
                    }
                }

                // Compare response status codes
                let bResps = (bOp["responses"] as? [String: Any]) ?? [:]
                let tResps = (tOp["responses"] as? [String: Any]) ?? [:]
                for code in Set(bResps.keys).union(tResps.keys).sorted() {
                    if tResps[code] != nil && bResps[code] == nil {
                        opChanged = true
                        added += 1
                        items.append(DiagramDiffItem(
                            id: "resp:add:\(method):\(path):\(code)",
                            kind: .added,
                            elementType: "NON-BREAKING • Response",
                            label: "\(opLabel) [\(code)]",
                            summary: "Response status added",
                            targetLine: approxLine(for: path, in: targetSource)
                        ))
                    } else if bResps[code] != nil && tResps[code] == nil {
                        opChanged = true
                        removed += 1
                        let is2xx = code.hasPrefix("2")
                        if is2xx { breakingCount += 1 }
                        items.append(DiagramDiffItem(
                            id: "resp:rm:\(method):\(path):\(code)",
                            kind: .removed,
                            elementType: "\(is2xx ? "BREAKING" : "NON-BREAKING") • Response",
                            label: "\(opLabel) [\(code)]",
                            summary: "Response status removed",
                            baseLine: approxLine(for: path, in: baseSource)
                        ))
                    }
                }

                if !opChanged {
                    unchanged += 1
                }
            }
        }

        // 2. Compare Component Schemas / Swagger 2.0 Definitions
        let baseSchemas = extractSchemas(base)
        let targetSchemas = extractSchemas(target)
        for sName in Set(baseSchemas.keys).union(targetSchemas.keys).sorted() {
            let bs = baseSchemas[sName]
            let ts = targetSchemas[sName]
            if ts != nil && bs == nil {
                added += 1
                items.append(DiagramDiffItem(
                    id: "schema:add:\(sName)",
                    kind: .added,
                    elementType: "NON-BREAKING • Schema",
                    label: sName,
                    summary: "New schema added",
                    targetLine: approxLine(for: sName, in: targetSource)
                ))
            } else if bs != nil && ts == nil {
                removed += 1
                breakingCount += 1
                items.append(DiagramDiffItem(
                    id: "schema:rm:\(sName)",
                    kind: .removed,
                    elementType: "BREAKING • Schema",
                    label: sName,
                    summary: "Schema removed",
                    baseLine: approxLine(for: sName, in: baseSource)
                ))
            } else if let bs, let ts {
                var schemaChanged = false
                let bReqSet = Set((bs["required"] as? [String]) ?? [])
                let tReqSet = Set((ts["required"] as? [String]) ?? [])
                let bProps = (bs["properties"] as? [String: Any]) ?? [:]
                let tProps = (ts["properties"] as? [String: Any]) ?? [:]

                for propName in Set(bProps.keys).union(tProps.keys).sorted() {
                    let bp = bProps[propName] as? [String: Any]
                    let tp = tProps[propName] as? [String: Any]
                    if tp != nil && bp == nil {
                        schemaChanged = true
                        added += 1
                        let isReq = tReqSet.contains(propName)
                        if isReq { breakingCount += 1 }
                        items.append(DiagramDiffItem(
                            id: "sprop:add:\(sName).\(propName)",
                            kind: .added,
                            elementType: "\(isReq ? "BREAKING" : "NON-BREAKING") • Schema Property",
                            label: "\(sName).\(propName)",
                            summary: isReq ? "New required property" : "Optional property added",
                            targetLine: approxLine(for: sName, in: targetSource)
                        ))
                    } else if bp != nil && tp == nil {
                        schemaChanged = true
                        removed += 1
                        breakingCount += 1
                        items.append(DiagramDiffItem(
                            id: "sprop:rm:\(sName).\(propName)",
                            kind: .removed,
                            elementType: "BREAKING • Schema Property",
                            label: "\(sName).\(propName)",
                            summary: "Property removed",
                            baseLine: approxLine(for: sName, in: baseSource)
                        ))
                    } else if let bp, let tp {
                        let bType = schemaTypeString(bp)
                        let tType = schemaTypeString(tp)
                        let bReq = bReqSet.contains(propName)
                        let tReq = tReqSet.contains(propName)
                        var pDiffs: [DiagramPropertyDiff] = []
                        var isBreaking = false
                        if bType != tType {
                            pDiffs.append(DiagramPropertyDiff(field: "type", beforeValue: bType, afterValue: tType))
                            isBreaking = true
                        }
                        if bReq != tReq {
                            pDiffs.append(DiagramPropertyDiff(field: "required", beforeValue: "\(bReq)", afterValue: "\(tReq)"))
                            if !bReq && tReq { isBreaking = true }
                        }
                        if !pDiffs.isEmpty {
                            schemaChanged = true
                            modified += 1
                            if isBreaking { breakingCount += 1 }
                            items.append(DiagramDiffItem(
                                id: "sprop:mod:\(sName).\(propName)",
                                kind: .modified,
                                elementType: "\(isBreaking ? "BREAKING" : "NON-BREAKING") • Schema Property",
                                label: "\(sName).\(propName)",
                                summary: pDiffs.map(\.field).joined(separator: ", ") + " changed",
                                propertyDiffs: pDiffs,
                                baseLine: approxLine(for: sName, in: baseSource),
                                targetLine: approxLine(for: sName, in: targetSource)
                            ))
                        }
                    }
                }
                if !schemaChanged {
                    unchanged += 1
                }
            }
        }

        // Put breaking changes first for faster review
        items.sort { lhs, rhs in
            let lBreak = lhs.elementType.hasPrefix("BREAKING")
            let rBreak = rhs.elementType.hasPrefix("BREAKING")
            if lBreak != rBreak { return lBreak && !rBreak }
            return lhs.label < rhs.label
        }

        var warnings: [String] = []
        if breakingCount > 0 {
            warnings.append("\(breakingCount) BREAKING change\(breakingCount == 1 ? "" : "s") detected.")
        }

        return DiagramDiffReport(
            format: .swagger,
            strategy: .openApiDiff,
            counts: DiagramDiffCounts(added: added, removed: removed, modified: modified, moved: 0, unchanged: unchanged),
            items: items,
            warnings: warnings
        )
    }

    private static func parseSpecObject(_ source: String) -> [String: Any]? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("{") {
            let cleaned = JSONDataValidator.stripJSONCommentsAndTrailingCommas(trimmed)
            if let data = cleaned.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return obj
            }
        }
        return SimpleYAMLParser.parse(trimmed) as? [String: Any]
    }

    private static func extractSchemas(_ spec: [String: Any]) -> [String: [String: Any]] {
        if let components = spec["components"] as? [String: Any],
           let schemas = components["schemas"] as? [String: [String: Any]] {
            return schemas
        }
        if let defs = spec["definitions"] as? [String: [String: Any]] {
            return defs
        }
        return [:]
    }

    private static func extractParamsMap(_ op: [String: Any]) -> [String: [String: Any]] {
        var map: [String: [String: Any]] = [:]
        guard let params = op["parameters"] as? [[String: Any]] else { return map }
        for p in params {
            if let name = p["name"] as? String {
                let loc = (p["in"] as? String) ?? "param"
                map["\(loc):\(name)"] = p
            }
        }
        return map
    }

    private static func paramTypeString(_ param: [String: Any]) -> String {
        if let schema = param["schema"] as? [String: Any] {
            return schemaTypeString(schema)
        }
        return schemaTypeString(param)
    }

    private static func schemaTypeString(_ schema: [String: Any]) -> String {
        if let ref = schema["$ref"] as? String {
            return ref.split(separator: "/").last.map(String.init) ?? ref
        }
        let typeStr = (schema["type"] as? String) ?? "object"
        if let fmt = schema["format"] as? String {
            return "\(typeStr)(\(fmt))"
        }
        if typeStr == "array", let items = schema["items"] as? [String: Any] {
            return "array<\(schemaTypeString(items))>"
        }
        return typeStr
    }

    private static func approxLine(for token: String, in text: String) -> Int? {
        let jsonNeedle = "\"\(token)\""
        let yamlNeedle = "\(token):"
        let lines = text.components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            if line.contains(jsonNeedle) { return idx + 1 }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(yamlNeedle) || trimmed.hasPrefix("- \(yamlNeedle)") {
                return idx + 1
            }
        }
        for (idx, line) in lines.enumerated() where line.contains(token) {
            return idx + 1
        }
        return nil
    }
}
