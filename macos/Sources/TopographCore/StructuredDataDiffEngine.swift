import Foundation

public enum StructuredDataDiffEngine {
    public static func diff(baseSource: String, targetSource: String) -> DiagramDiffReport {
        let baseObj = parseStructuredValue(baseSource)
        let targetObj = parseStructuredValue(targetSource)

        guard let baseObj, let targetObj else {
            return lineFallbackDiff(baseSource: baseSource, targetSource: targetSource)
        }

        var items: [DiagramDiffItem] = []
        var unchanged = 0
        compareValues(
            base: baseObj,
            target: targetObj,
            path: "$",
            baseSource: baseSource,
            targetSource: targetSource,
            items: &items,
            unchanged: &unchanged,
            limit: 500
        )

        let added = items.filter { $0.kind == .added }.count
        let removed = items.filter { $0.kind == .removed }.count
        let modified = items.filter { $0.kind == .modified }.count
        var warnings: [String] = []
        if items.count >= 500 {
            warnings.append("Diff truncated at 500 changes.")
        }

        return DiagramDiffReport(
            format: .jsonData,
            strategy: .jsonDataDiff,
            counts: DiagramDiffCounts(added: added, removed: removed, modified: modified, moved: 0, unchanged: unchanged),
            items: items,
            warnings: warnings
        )
    }

    private static func parseStructuredValue(_ source: String) -> Any? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [:] as [String: Any] }
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            let cleaned = JSONDataValidator.stripJSONCommentsAndTrailingCommas(trimmed)
            if let data = cleaned.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                return obj
            }
        }
        return SimpleYAMLParser.parse(trimmed)
    }

    private static func compareValues(
        base: Any,
        target: Any,
        path: String,
        baseSource: String,
        targetSource: String,
        items: inout [DiagramDiffItem],
        unchanged: inout Int,
        limit: Int
    ) {
        if items.count >= limit { return }

        if let bDict = base as? [String: Any], let tDict = target as? [String: Any] {
            let keys = Set(bDict.keys).union(tDict.keys).sorted()
            for key in keys {
                if items.count >= limit { return }
                let childPath = path == "$" ? "$.\(key)" : "\(path).\(key)"
                switch (bDict[key], tDict[key]) {
                case (nil, let tv?):
                    items.append(DiagramDiffItem(
                        id: "add:\(childPath)",
                        kind: .added,
                        elementType: typeLabel(tv),
                        label: childPath,
                        summary: "Added",
                        propertyDiffs: [DiagramPropertyDiff(field: "value", beforeValue: nil, afterValue: preview(tv))],
                        targetLine: approxLine(forKey: key, in: targetSource)
                    ))
                case (let bv?, nil):
                    items.append(DiagramDiffItem(
                        id: "rm:\(childPath)",
                        kind: .removed,
                        elementType: typeLabel(bv),
                        label: childPath,
                        summary: "Removed",
                        propertyDiffs: [DiagramPropertyDiff(field: "value", beforeValue: preview(bv), afterValue: nil)],
                        baseLine: approxLine(forKey: key, in: baseSource)
                    ))
                case (let bv?, let tv?):
                    compareValues(
                        base: bv,
                        target: tv,
                        path: childPath,
                        baseSource: baseSource,
                        targetSource: targetSource,
                        items: &items,
                        unchanged: &unchanged,
                        limit: limit
                    )
                case (nil, nil):
                    break
                }
            }
            return
        }

        if let bArr = base as? [Any], let tArr = target as? [Any] {
            let maxCount = max(bArr.count, tArr.count)
            for i in 0..<maxCount {
                if items.count >= limit { return }
                let elemPath = "\(path)[\(i)]"
                if i >= bArr.count {
                    items.append(DiagramDiffItem(
                        id: "add:\(elemPath)",
                        kind: .added,
                        elementType: typeLabel(tArr[i]),
                        label: elemPath,
                        summary: "Array item added",
                        propertyDiffs: [DiagramPropertyDiff(field: "value", beforeValue: nil, afterValue: preview(tArr[i]))]
                    ))
                } else if i >= tArr.count {
                    items.append(DiagramDiffItem(
                        id: "rm:\(elemPath)",
                        kind: .removed,
                        elementType: typeLabel(bArr[i]),
                        label: elemPath,
                        summary: "Array item removed",
                        propertyDiffs: [DiagramPropertyDiff(field: "value", beforeValue: preview(bArr[i]), afterValue: nil)]
                    ))
                } else {
                    compareValues(
                        base: bArr[i],
                        target: tArr[i],
                        path: elemPath,
                        baseSource: baseSource,
                        targetSource: targetSource,
                        items: &items,
                        unchanged: &unchanged,
                        limit: limit
                    )
                }
            }
            return
        }

        let bPrev = preview(base)
        let tPrev = preview(target)
        let bType = typeLabel(base)
        let tType = typeLabel(target)
        if bPrev == tPrev && bType == tType {
            unchanged += 1
        } else {
            items.append(DiagramDiffItem(
                id: "mod:\(path)",
                kind: .modified,
                elementType: bType == tType ? tType : "\(bType) → \(tType)",
                label: path,
                summary: "Value changed",
                propertyDiffs: [DiagramPropertyDiff(field: "value", beforeValue: bPrev, afterValue: tPrev)],
                baseLine: approxLine(forKey: lastKeySegment(path), in: baseSource),
                targetLine: approxLine(forKey: lastKeySegment(path), in: targetSource)
            ))
        }
    }

    private static func lineFallbackDiff(baseSource: String, targetSource: String) -> DiagramDiffReport {
        let bLines = baseSource.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let tLines = targetSource.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let maxN = max(bLines.count, tLines.count)
        var items: [DiagramDiffItem] = []
        var unchanged = 0
        for i in 0..<maxN {
            let b = i < bLines.count ? bLines[i] : nil
            let t = i < tLines.count ? tLines[i] : nil
            if b == t {
                unchanged += 1
            } else if let t, b == nil {
                items.append(DiagramDiffItem(
                    id: "line:add:\(i + 1)",
                    kind: .added,
                    elementType: "Line",
                    label: "Line \(i + 1)",
                    summary: t.trimmingCharacters(in: .whitespaces),
                    propertyDiffs: [DiagramPropertyDiff(field: "text", beforeValue: nil, afterValue: String(t.prefix(120)))],
                    targetLine: i + 1
                ))
            } else if let b, t == nil {
                items.append(DiagramDiffItem(
                    id: "line:rm:\(i + 1)",
                    kind: .removed,
                    elementType: "Line",
                    label: "Line \(i + 1)",
                    summary: b.trimmingCharacters(in: .whitespaces),
                    propertyDiffs: [DiagramPropertyDiff(field: "text", beforeValue: String(b.prefix(120)), afterValue: nil)],
                    baseLine: i + 1
                ))
            } else if let b, let t {
                items.append(DiagramDiffItem(
                    id: "line:mod:\(i + 1)",
                    kind: .modified,
                    elementType: "Line",
                    label: "Line \(i + 1)",
                    summary: "Content changed",
                    propertyDiffs: [DiagramPropertyDiff(field: "text", beforeValue: String(b.prefix(120)), afterValue: String(t.prefix(120)))],
                    baseLine: i + 1,
                    targetLine: i + 1
                ))
            }
            if items.count >= 500 { break }
        }
        return DiagramDiffReport(
            format: .jsonData,
            strategy: .jsonDataDiff,
            counts: DiagramDiffCounts(
                added: items.filter { $0.kind == .added }.count,
                removed: items.filter { $0.kind == .removed }.count,
                modified: items.filter { $0.kind == .modified }.count,
                moved: 0,
                unchanged: unchanged
            ),
            items: items,
            warnings: ["Text-level diff used (input is not strict JSON)."]
        )
    }

    private static func typeLabel(_ value: Any) -> String {
        if value is NSNull { return "Null" }
        if value is [String: Any] { return "Object" }
        if value is [Any] { return "Array" }
        if value is String { return "String" }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return "Bool" }
            return "Number"
        }
        return "Value"
    }

    private static func preview(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let s = value as? String {
            let trimmed = s.count > 80 ? String(s.prefix(77)) + "…" : s
            return "\"\(trimmed)\""
        }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        }
        if let dict = value as? [String: Any] { return "{ \(dict.count) keys }" }
        if let arr = value as? [Any] { return "[ \(arr.count) items ]" }
        return String(describing: value)
    }

    private static func lastKeySegment(_ path: String) -> String {
        if let dot = path.lastIndex(of: ".") {
            let seg = String(path[path.index(after: dot)...])
            return seg.components(separatedBy: "[").first ?? seg
        }
        return ""
    }

    private static func approxLine(forKey key: String, in text: String) -> Int? {
        guard !key.isEmpty else { return nil }
        let jsonNeedle = "\"\(key)\""
        let yamlNeedle = "\(key):"
        for (idx, line) in text.components(separatedBy: "\n").enumerated() {
            if line.contains(jsonNeedle) { return idx + 1 }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(yamlNeedle) || trimmed.hasPrefix("- \(yamlNeedle)") {
                return idx + 1
            }
        }
        return nil
    }
}

/// Lightweight, dependency-free YAML block parser supporting nested maps, sequences,
/// inline JSON collections, quoted/unquoted scalars, booleans, numbers, null, and comments.
public enum SimpleYAMLParser {
    private struct Line {
        let indent: Int
        let text: String
    }

    public static func parse(_ source: String) -> Any? {
        let rawLines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var lines: [Line] = []
        for raw in rawLines {
            let stripped = stripComment(raw)
            let trimmed = stripped.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed == "---" || trimmed == "..." {
                continue
            }
            let indent = stripped.prefix(while: { $0 == " " }).count
            lines.append(Line(indent: indent, text: trimmed))
        }
        guard !lines.isEmpty else { return nil }

        // Require at least one YAML mapping or sequence marker so arbitrary prose isn't coerced to a scalar.
        let looksLikeYAML = lines.contains { line in
            line.text.hasPrefix("- ") || line.text == "-" || splitKeyValue(line.text) != nil
        }
        guard looksLikeYAML else { return nil }

        var index = 0
        guard let value = parseNode(lines: lines, index: &index, minIndent: lines[0].indent) else {
            return nil
        }
        return value
    }

    private static func parseNode(lines: [Line], index: inout Int, minIndent: Int) -> Any? {
        guard index < lines.count else { return NSNull() }
        let line = lines[index]
        if line.indent < minIndent { return NSNull() }
        if line.text == "-" || line.text.hasPrefix("- ") {
            return parseSequence(lines: lines, index: &index, baseIndent: line.indent)
        }
        if splitKeyValue(line.text) != nil {
            return parseMapping(lines: lines, index: &index, baseIndent: line.indent)
        }
        index += 1
        return parseScalar(line.text)
    }

    private static func parseMapping(lines: [Line], index: inout Int, baseIndent: Int) -> [String: Any] {
        var dict: [String: Any] = [:]
        while index < lines.count {
            let line = lines[index]
            if line.indent < baseIndent { break }
            if line.indent > baseIndent {
                index += 1
                continue
            }
            if line.text == "-" || line.text.hasPrefix("- ") {
                break
            }
            guard let (key, rest) = splitKeyValue(line.text) else {
                index += 1
                continue
            }
            index += 1
            let trimmedRest = rest.trimmingCharacters(in: .whitespaces)
            if trimmedRest.isEmpty || trimmedRest == "|" || trimmedRest == ">" || trimmedRest == "|-" || trimmedRest == ">-" {
                if trimmedRest.hasPrefix("|") || trimmedRest.hasPrefix(">") {
                    var blockLines: [String] = []
                    let blockMinIndent = baseIndent + 1
                    while index < lines.count && lines[index].indent >= blockMinIndent {
                        blockLines.append(lines[index].text)
                        index += 1
                    }
                    dict[key] = blockLines.joined(separator: trimmedRest.hasPrefix("|") ? "\n" : " ")
                } else if index < lines.count && lines[index].indent > baseIndent {
                    dict[key] = parseNode(lines: lines, index: &index, minIndent: lines[index].indent) ?? NSNull()
                } else if index < lines.count && lines[index].indent == baseIndent && (lines[index].text == "-" || lines[index].text.hasPrefix("- ")) {
                    dict[key] = parseSequence(lines: lines, index: &index, baseIndent: baseIndent)
                } else {
                    dict[key] = NSNull()
                }
            } else {
                dict[key] = parseScalar(trimmedRest)
            }
        }
        return dict
    }

    private static func parseSequence(lines: [Line], index: inout Int, baseIndent: Int) -> [Any] {
        var arr: [Any] = []
        while index < lines.count {
            let line = lines[index]
            if line.indent < baseIndent { break }
            if line.indent > baseIndent {
                index += 1
                continue
            }
            guard line.text == "-" || line.text.hasPrefix("- ") else {
                break
            }
            let afterDash = line.text == "-" ? "" : String(line.text.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            index += 1

            if afterDash.isEmpty {
                if index < lines.count && lines[index].indent > baseIndent {
                    arr.append(parseNode(lines: lines, index: &index, minIndent: lines[index].indent) ?? NSNull())
                } else {
                    arr.append(NSNull())
                }
            } else if let (k, rest) = splitKeyValue(afterDash) {
                var itemDict: [String: Any] = [:]
                let trimmedRest = rest.trimmingCharacters(in: .whitespaces)
                if trimmedRest.isEmpty {
                    if index < lines.count && lines[index].indent > baseIndent {
                        itemDict[k] = parseNode(lines: lines, index: &index, minIndent: lines[index].indent) ?? NSNull()
                    } else {
                        itemDict[k] = NSNull()
                    }
                } else {
                    itemDict[k] = parseScalar(trimmedRest)
                }
                while index < lines.count && lines[index].indent > baseIndent {
                    let sub = lines[index]
                    if sub.text == "-" || sub.text.hasPrefix("- ") { break }
                    guard let (sk, srest) = splitKeyValue(sub.text) else {
                        index += 1
                        continue
                    }
                    let subIndent = sub.indent
                    index += 1
                    let tRest = srest.trimmingCharacters(in: .whitespaces)
                    if tRest.isEmpty {
                        if index < lines.count && lines[index].indent > subIndent {
                            itemDict[sk] = parseNode(lines: lines, index: &index, minIndent: lines[index].indent) ?? NSNull()
                        } else {
                            itemDict[sk] = NSNull()
                        }
                    } else {
                        itemDict[sk] = parseScalar(tRest)
                    }
                }
                arr.append(itemDict)
            } else {
                arr.append(parseScalar(afterDash))
            }
        }
        return arr
    }

    private static func splitKeyValue(_ text: String) -> (String, String)? {
        let chars = Array(text)
        var inSingle = false
        var inDouble = false
        var escaped = false

        for i in chars.indices {
            let ch = chars[i]
            if escaped {
                escaped = false
                continue
            }
            if inDouble && ch == "\\" {
                escaped = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                continue
            }
            if ch == ":" && !inSingle && !inDouble {
                let nextIsBoundary = (i + 1 == chars.count) || chars[i + 1] == " " || chars[i + 1] == "\t"
                if nextIsBoundary {
                    let rawKey = String(chars[..<i]).trimmingCharacters(in: .whitespaces)
                    guard !rawKey.isEmpty else { return nil }
                    let key = unquote(rawKey)
                    let val = i + 1 < chars.count ? String(chars[(i + 1)...]) : ""
                    return (key, val)
                }
            }
        }
        return nil
    }

    private static func parseScalar(_ raw: String) -> Any {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return NSNull() }
        if (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) || (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) {
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                return obj
            }
        }
        if (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2) ||
           (trimmed.hasPrefix("'") && trimmed.hasSuffix("'") && trimmed.count >= 2) {
            return unquote(trimmed)
        }
        switch trimmed.lowercased() {
        case "null", "~":
            return NSNull()
        case "true":
            return NSNumber(value: true)
        case "false":
            return NSNumber(value: false)
        default:
            break
        }
        if let intVal = Int(trimmed) {
            return NSNumber(value: intVal)
        }
        if let doubleVal = Double(trimmed), trimmed.contains(".") || trimmed.lowercased().contains("e") {
            return NSNumber(value: doubleVal)
        }
        return trimmed
    }

    private static func unquote(_ s: String) -> String {
        if s.hasPrefix("\"") && s.hasSuffix("\"") && s.count >= 2 {
            let inner = String(s.dropFirst().dropLast())
            return inner
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        if s.hasPrefix("'") && s.hasSuffix("'") && s.count >= 2 {
            return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return s
    }

    private static func stripComment(_ line: String) -> String {
        let chars = Array(line)
        var inSingle = false
        var inDouble = false
        var escaped = false
        for i in chars.indices {
            let ch = chars[i]
            if escaped {
                escaped = false
                continue
            }
            if inDouble && ch == "\\" {
                escaped = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == "#" && !inSingle && !inDouble {
                if i == 0 || chars[i - 1] == " " || chars[i - 1] == "\t" {
                    return String(chars[..<i])
                }
            }
        }
        return line
    }
}
