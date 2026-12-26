import SwiftUI
import TopographCore

struct ChatMarkdownMessageView: View {
    let message: BranchChatMessage
    let agentDisplayName: String
    let theme: StudioThemeColors
    let isStreamingAny: Bool
    let validWorkspacePaths: Set<String>
    let onOpenFile: (String, Bool) -> Void
    let onInspectDiagram: (MarkdownMediaItem) -> Void
    let onCopyText: (String, String) -> Void
    let onSaveCodeBlock: ((String, String, String) -> Void)?
    let onOpenLink: ((URL) -> Void)?
    let onQuoteText: ((String, String, String?) -> Void)?
    let onRetry: (() -> Void)?

    init(
        message: BranchChatMessage,
        agentDisplayName: String,
        theme: StudioThemeColors,
        isStreamingAny: Bool,
        validWorkspacePaths: Set<String>,
        onOpenFile: @escaping (String, Bool) -> Void,
        onInspectDiagram: @escaping (MarkdownMediaItem) -> Void,
        onCopyText: @escaping (String, String) -> Void,
        onSaveCodeBlock: ((String, String, String) -> Void)? = nil,
        onOpenLink: ((URL) -> Void)? = nil,
        onQuoteText: ((String, String, String?) -> Void)? = nil,
        onRetry: (() -> Void)?
    ) {
        self.message = message
        self.agentDisplayName = agentDisplayName
        self.theme = theme
        self.isStreamingAny = isStreamingAny
        self.validWorkspacePaths = validWorkspacePaths
        self.onOpenFile = onOpenFile
        self.onInspectDiagram = onInspectDiagram
        self.onCopyText = onCopyText
        self.onSaveCodeBlock = onSaveCodeBlock
        self.onOpenLink = onOpenLink
        self.onQuoteText = onQuoteText
        self.onRetry = onRetry
    }

    @State private var isToolsExpanded: Bool = false
    @State private var copiedBlockID: String? = nil
    @State private var didCopyMessage: Bool = false

    private var isUser: Bool { message.role == "user" }
    private var isStreaming: Bool { message.status == "streaming" }

    private var parsedBlocks: [ChatMarkdownBlock] {
        ChatMarkdownParser.parse(message.text)
    }

    private var referencedFiles: [String] {
        guard !isUser else { return [] }
        return ChatMarkdownParser.extractReferencedWorkspaceFiles(
            text: message.text,
            toolSummaries: message.toolEvents.map(\.summary),
            validRelativePaths: validWorkspacePaths,
            limit: 10
        )
    }

    var body: some View {
        Group {
            if isUser {
                userMessageView
            } else {
                assistantMessageView
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            if let onOpenLink {
                onOpenLink(url)
                return .handled
            }
            return .systemAction
        })
    }

    private func splitLeadingQuotes(from text: String) -> (quotes: [String], body: String) {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var quoteBlocks: [String] = []
        var currentQuote: [String] = []
        var idx = 0
        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(">") {
                var content = String(trimmed.dropFirst())
                if content.hasPrefix(" ") { content.removeFirst() }
                currentQuote.append(content)
                idx += 1
            } else if trimmed.isEmpty && !currentQuote.isEmpty {
                quoteBlocks.append(currentQuote.joined(separator: "\n"))
                currentQuote.removeAll()
                idx += 1
            } else {
                break
            }
        }
        if !currentQuote.isEmpty {
            quoteBlocks.append(currentQuote.joined(separator: "\n"))
        }
        let remainder = lines.dropFirst(idx).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (quoteBlocks, remainder)
    }

    // MARK: - User Message Bubble

    private var userMessageView: some View {
        VStack(alignment: .trailing, spacing: 5) {
            if let ctx = message.attachedContext, !ctx.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 9))
                    Text(ctx)
                        .font(.system(size: 10, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(theme.controlBackground)
                .foregroundStyle(theme.secondaryText)
                .clipShape(Capsule())
            }

            if !message.imagePaths.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(message.imagePaths, id: \.self) { path in
                            let imgURL = URL(fileURLWithPath: path)
                            if let nsImg = NSImage(contentsOfFile: path) {
                                Button {
                                    onInspectDiagram(MarkdownMediaItem(
                                        kind: .image,
                                        title: imgURL.lastPathComponent,
                                        imageFileURL: imgURL
                                    ))
                                } label: {
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 72, height: 72)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(theme.hairline, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("Click to preview \(imgURL.lastPathComponent)")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            let split = splitLeadingQuotes(from: message.text)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(split.quotes.enumerated()), id: \.offset) { _, qText in
                    Text(qText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                        .padding(.leading, 10)
                        .padding(.trailing, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.controlBackground.opacity(0.55))
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(theme.accent.opacity(0.75))
                                .frame(width: 2.5)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                if !split.body.isEmpty {
                    userMessageRichText(split.body)
                } else if split.quotes.isEmpty {
                    userMessageRichText(message.text)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(theme.accent.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(theme.accent.opacity(0.28), lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 36)
    }

    // MARK: - Assistant Message (Open Editorial Layout)

    private var assistantMessageView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(message.status == "error" ? Color.red : theme.accentNominal)
                    .frame(width: 7, height: 7)
                Text(agentDisplayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(message.status == "error" ? .red : theme.primaryText)
                if isStreaming {
                    ProgressView().controlSize(.mini)
                } else if let ms = message.durationMs, ms > 0 {
                    Text("\(String(format: "%.1f", Double(ms) / 1000.0))s")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                }
                Spacer()
            }

            if !message.toolEvents.isEmpty {
                toolTimelineCard
            }

            if !message.text.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(parsedBlocks) { block in
                        if case .divider = block {
                            renderBlock(block)
                        } else if let onQuoteText {
                            QuotableChatBlockWrapper(
                                theme: theme,
                                onQuote: {
                                    onQuoteText(block.plainTextForQuote, message.messageID, message.text)
                                },
                                onCopy: {
                                    onCopyText(block.plainTextForQuote, "Block")
                                }
                            ) {
                                renderBlock(block)
                            }
                        } else {
                            renderBlock(block)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if isStreaming {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Thinking…")
                        .font(.system(size: 12.5).italic())
                        .foregroundStyle(theme.tertiaryText)
                }
                .padding(.vertical, 2)
            }

            if !referencedFiles.isEmpty {
                referencedFilesStrip
            }

            if !isStreaming && (!message.text.isEmpty || message.status == "error") {
                messageFooterActions
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Collapsible Tool Activity Timeline

    private var toolTimelineCard: some View {
        let count = message.toolEvents.count
        let lastTool = message.toolEvents.last
        let hasError = message.toolEvents.contains(where: \.isError)
        let expanded = isToolsExpanded || (isStreaming && count <= 5)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isToolsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(theme.tertiaryText)
                        .frame(width: 10)

                    if isStreaming, let lastTool {
                        ProgressView().controlSize(.mini)
                        Text("Running \(lastTool.toolName)…")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                    } else {
                        Image(systemName: hasError ? "exclamationmark.triangle.fill" : "wrench.and.screwdriver.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(hasError ? theme.accentAmber : theme.secondaryText)
                        Text("Used \(count) tool\(count == 1 ? "" : "s")")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }

                    Spacer()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                Rectangle().fill(theme.hairline).frame(height: 1)
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(message.toolEvents) { te in
                        toolEventRow(te)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
            }
        }
        .background(theme.controlBackground.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func toolEventRow(_ te: BranchChatToolEvent) -> some View {
        let matchedRel = ChatMarkdownParser.extractReferencedWorkspaceFiles(
            text: "",
            toolSummaries: [te.summary],
            validRelativePaths: validWorkspacePaths,
            limit: 1
        ).first

        return HStack(spacing: 6) {
            Image(systemName: te.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 9))
                .foregroundStyle(te.isError ? .red : theme.accentNominal.opacity(0.85))
            Text(te.toolName)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.primaryText)
            if let matchedRel {
                Button {
                    onOpenFile(matchedRel, false)
                } label: {
                    Text(matchedRel)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.accent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.plain)
                .help("Open \(matchedRel) in editor")
            } else if !te.summary.isEmpty {
                Text(te.summary)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Rich Markdown Block Rendering

    @ViewBuilder
    private func renderBlock(_ block: ChatMarkdownBlock) -> some View {
        switch block {
        case .heading(_, let level, let text):
            inlineMarkdownText(
                text,
                font: .system(size: level == 1 ? 16 : (level == 2 ? 14.5 : 13.5), weight: .bold)
            )
            .padding(.top, level <= 2 ? 5 : 2)

        case .paragraph(_, let text):
            inlineMarkdownText(text, font: .system(size: 13))
                .lineSpacing(2.5)

        case .bulletList(_, let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("•")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .padding(.top, 0.5)
                        inlineMarkdownText(item, font: .system(size: 13))
                            .lineSpacing(2)
                    }
                }
            }

        case .numberedList(_, let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(item.number).")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.secondaryText)
                            .frame(minWidth: 18, alignment: .trailing)
                        inlineMarkdownText(item.text, font: .system(size: 13))
                            .lineSpacing(2)
                    }
                }
            }

        case .blockquote(_, let text):
            inlineMarkdownText(text, font: .system(size: 12.5))
                .foregroundStyle(theme.secondaryText)
                .lineSpacing(2)
                .padding(.vertical, 3)
                .padding(.leading, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(theme.accent.opacity(0.65))
                        .frame(width: 3)
                }

        case .table(_, let headers, let rows):
            tableBlockView(headers: headers, rows: rows)

        case .codeBlock(let id, let language, let code):
            codeBlockCard(id: id, language: language, code: code)

        case .divider:
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)
                .padding(.vertical, 3)
        }
    }

    private func inlineMarkdownText(_ raw: String, font: Font) -> some View {
        let attributed: AttributedString = {
            if let parsed = try? AttributedString(
                markdown: raw,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            ) {
                return parsed
            }
            return AttributedString(raw)
        }()
        return Text(attributed)
            .font(font)
            .foregroundStyle(theme.primaryText)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func userMessageRichText(_ raw: String) -> some View {
        let ns = raw as NSString
        let matches = ChatMarkdownParser.displayQuotePillRegex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return AnyView(inlineMarkdownText(raw, font: .system(size: 13)))
        }
        var combined = AttributedString()
        var cursor = 0
        for m in matches where m.numberOfRanges >= 2 {
            let full = m.range(at: 0)
            let labelRange = m.range(at: 1)
            if full.location > cursor {
                let plain = ns.substring(with: NSRange(location: cursor, length: full.location - cursor))
                var seg = (try? AttributedString(markdown: plain, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(plain)
                seg.foregroundColor = theme.primaryText
                combined.append(seg)
            }
            let label = ns.substring(with: labelRange)
            var pill = AttributedString(" ❝ \(label) ")
            pill.foregroundColor = theme.accent
            pill.backgroundColor = theme.accent.opacity(0.16)
            pill.font = .system(size: 12, weight: .semibold)
            combined.append(pill)
            cursor = full.location + full.length
        }
        if cursor < ns.length {
            let tail = ns.substring(from: cursor)
            var seg = (try? AttributedString(markdown: tail, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(tail)
            seg.foregroundColor = theme.primaryText
            combined.append(seg)
        }
        return AnyView(
            Text(combined)
                .font(.system(size: 13))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        )
    }

    private func computeColumnWidths(headers: [String], rows: [[String]]) -> [CGFloat] {
        let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
        guard colCount > 0 else { return [] }
        return (0..<colCount).map { col in
            var maxLen = (col < headers.count ? headers[col].count : 0)
            for r in rows where col < r.count {
                // Approximate rendered length (ignoring raw link URLs)
                let cleaned = r[col].replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression)
                maxLen = max(maxLen, cleaned.count)
            }
            if maxLen <= 14 { return 120 }
            if maxLen <= 24 { return 165 }
            if maxLen <= 48 { return 230 }
            if maxLen <= 90 { return 310 }
            return 420
        }
    }

    private func tableBlockView(headers: [String], rows: [[String]]) -> some View {
        let widths = computeColumnWidths(headers: headers, rows: rows)
        return ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                // Header Row
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, header in
                        let w = colIdx < widths.count ? widths[colIdx] : 180
                        inlineMarkdownText(header, font: .system(size: 11.5, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(width: w, alignment: .topLeading)
                            .fixedSize(horizontal: false, vertical: true)
                        if colIdx < headers.count - 1 {
                            Rectangle().fill(theme.hairline).frame(width: 1)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .background(theme.cardHeaderBackground)

                // Body Rows
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    Rectangle().fill(theme.hairline).frame(height: 1)
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cell in
                            let w = colIdx < widths.count ? widths[colIdx] : 180
                            inlineMarkdownText(cell, font: .system(size: 11.5))
                                .lineSpacing(2.0)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(width: w, alignment: .topLeading)
                                .fixedSize(horizontal: false, vertical: true)
                            if colIdx < row.count - 1 {
                                Rectangle().fill(theme.hairline).frame(width: 1)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .background(rowIdx % 2 == 1 ? theme.controlBackground.opacity(0.32) : theme.cardBackground)
                }
            }
            .background(theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(theme.hairline, lineWidth: 1)
            )
        }
    }

    private func codeBlockCard(id: String, language: String, code: String) -> some View {
        let isDiagram = ["plantuml", "puml"].contains(language)
        let label = language.isEmpty ? "code" : language
        let justCopied = copiedBlockID == id

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(label.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)

                Spacer()

                if isDiagram && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        let title = extractDiagramTitle(from: code) ?? "Chat PlantUML Diagram"
                        let item = MarkdownMediaItem(
                            kind: .plantUML,
                            title: title,
                            plantUMLSource: code
                        )
                        onInspectDiagram(item)
                    } label: {
                        Label("Inspect", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Open crisp vector diagram viewer")
                }

                if let onSaveCodeBlock, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        onSaveCodeBlock(language, code, suggestArtifactFilename(language: language, code: code))
                    } label: {
                        Label("Save…", systemImage: "square.and.arrow.down")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Save this block directly to a file or branch")
                }

                Button {
                    onCopyText(code, "Code block")
                    copiedBlockID = id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if copiedBlockID == id { copiedBlockID = nil }
                    }
                } label: {
                    Label(justCopied ? "Copied" : "Copy", systemImage: justCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(justCopied ? theme.accentNominal : theme.secondaryText)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(theme.cardHeaderBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.primaryText)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func extractDiagramTitle(from source: String) -> String? {
        for line in source.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.lowercased().hasPrefix("title ") {
                let val = String(t.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                if !val.isEmpty { return val }
            }
        }
        return nil
    }

    private func suggestArtifactFilename(language: String, code: String) -> String {
        let lower = language.lowercased()
        let ext: String
        switch lower {
        case "plantuml", "puml", "pu": ext = "puml"
        case "mermaid", "mmd": ext = "mmd"
        case "sql", "postgres", "postgresql": ext = "sql"
        case "dbml": ext = "dbml"
        case "yaml", "yml": ext = "yaml"
        case "json": ext = "json"
        case "markdown", "md": ext = "md"
        case "bpmn", "xml": ext = "bpmn"
        case "drawio": ext = "drawio"
        default: ext = lower.isEmpty ? "md" : lower
        }
        if let title = extractDiagramTitle(from: code) {
            let slug = title.lowercased()
                .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            if !slug.isEmpty {
                return "\(String(slug.prefix(40))).\(ext)"
            }
        }
        for line in code.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("# ") {
                let heading = String(t.dropFirst(2)).lowercased()
                    .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                if !heading.isEmpty {
                    return "\(String(heading.prefix(40))).\(ext)"
                }
            }
        }
        return "artifact.\(ext)"
    }

    // MARK: - Whiteboard-Style Referenced Files Strip

    private var referencedFilesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(referencedFiles, id: \.self) { rel in
                    HStack(spacing: 0) {
                        Button {
                            onOpenFile(rel, false)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(theme.accent)
                                Text(rel)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                            }
                            .padding(.leading, 8)
                            .padding(.trailing, 5)
                            .padding(.vertical, 3.5)
                        }
                        .buttonStyle(.plain)
                        .help("Open \(rel) (switches to side-by-side if full-screen)")

                        Button {
                            onOpenFile(rel, true)
                        } label: {
                            Image(systemName: "rectangle.split.2x1")
                                .font(.system(size: 9))
                                .foregroundStyle(theme.tertiaryText)
                                .padding(.trailing, 7)
                                .padding(.leading, 2)
                                .padding(.vertical, 3.5)
                        }
                        .buttonStyle(.plain)
                        .help("Open \(rel) in Split View")
                    }
                    .background(theme.controlBackground)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(theme.hairline, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - Message Footer Actions

    private var messageFooterActions: some View {
        HStack(spacing: 10) {
            if let onQuoteText, !message.text.isEmpty {
                Button {
                    let snippet = message.text.count > 600 ? String(message.text.prefix(600)) + "…" : message.text
                    onQuoteText(snippet, message.messageID, message.text)
                } label: {
                    Label("Quote", systemImage: "quote.opening")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.tertiaryText)
                }
                .buttonStyle(.plain)
                .help("Quote selected text (or excerpt) in your reply — ⌘⇧Q")
            }

            Button {
                onCopyText(message.text, "Assistant message")
                didCopyMessage = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    didCopyMessage = false
                }
            } label: {
                Label(didCopyMessage ? "Copied" : "Copy", systemImage: didCopyMessage ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5))
                    .foregroundStyle(didCopyMessage ? theme.accentNominal : theme.tertiaryText)
            }
            .buttonStyle(.plain)

            if let onRetry {
                Button {
                    onRetry()
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.tertiaryText)
                }
                .buttonStyle(.plain)
                .disabled(isStreamingAny)
            }

            Spacer()
        }
        .padding(.top, 1)
    }
}

private struct QuotableChatBlockWrapper<Content: View>: View {
    let theme: StudioThemeColors
    let onQuote: () -> Void
    let onCopy: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var isHovering: Bool = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(isHovering ? theme.accent.opacity(0.45) : Color.clear)
                        .frame(width: 2.5)
                }

            if isHovering {
                Button(action: onQuote) {
                    Label("Quote", systemImage: "quote.opening")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(theme.cardBackground.opacity(0.96))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().stroke(theme.accent.opacity(0.35), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                }
                .buttonStyle(.plain)
                .offset(x: -2, y: -4)
                .help("Quote selected text or this entire block inline at cursor")
            }
        }
        .onHover { hovering in
            isHovering = hovering
        }
        .contextMenu {
            Button("Quote Selection / Block") {
                onQuote()
            }
            Button("Copy Block") {
                onCopy()
            }
        }
    }
}
