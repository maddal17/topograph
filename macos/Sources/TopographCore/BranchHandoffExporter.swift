import Foundation

public struct BranchReadinessReport: Sendable, Equatable {
    public let branchName: String
    public let displayTitle: String
    public let baseBranch: String
    public let aheadCount: Int
    public let behindCount: Int
    public let changedFiles: [GitCommitFileChange]
    public let openReviewCount: Int
    public let resolvedReviewCount: Int
    public let lintErrorCount: Int
    public let lintWarningCount: Int
    public let driftIssueCount: Int
    public let lintIssues: [WorkspaceLintIssue]

    public var hasBlockingIssues: Bool {
        lintErrorCount > 0 || openReviewCount > 0
    }

    public init(
        branchName: String,
        displayTitle: String,
        baseBranch: String,
        aheadCount: Int,
        behindCount: Int,
        changedFiles: [GitCommitFileChange],
        openReviewCount: Int,
        resolvedReviewCount: Int,
        lintErrorCount: Int,
        lintWarningCount: Int,
        driftIssueCount: Int,
        lintIssues: [WorkspaceLintIssue]
    ) {
        self.branchName = branchName
        self.displayTitle = displayTitle
        self.baseBranch = baseBranch
        self.aheadCount = aheadCount
        self.behindCount = behindCount
        self.changedFiles = changedFiles
        self.openReviewCount = openReviewCount
        self.resolvedReviewCount = resolvedReviewCount
        self.lintErrorCount = lintErrorCount
        self.lintWarningCount = lintWarningCount
        self.driftIssueCount = driftIssueCount
        self.lintIssues = lintIssues
    }
}

public enum BranchHandoffExporter {
    public static func buildReadinessReport(
        repoRootURL: URL,
        branchName: String,
        displayTitle: String,
        baseBranch: String,
        ahead: Int,
        behind: Int,
        config: TopographLintConfig
    ) -> BranchReadinessReport {
        let changed = GitService.changedFilesAgainstBase(baseBranch: baseBranch, repoRootURL: repoRootURL)
        let store = ReviewAnnotationStore(workspaceURL: repoRootURL)
        let allReviews = store.loadAll()
        let openReviews = allReviews.filter { $0.status == .open && !$0.isGhostSuggestion }.count
        let resolvedReviews = allReviews.filter { $0.status == .resolved || $0.status == .dismissed }.count

        let scan = WorkspaceScanner.scan(rootURL: repoRootURL)
        let files = WorkspaceLintEngine.collectFiles(from: scan.rootNode, ignoredPaths: config.ignoredPaths)
        let lintReport = WorkspaceLintEngine.lintWorkspace(rootURL: repoRootURL, files: files, config: config)
        let driftCount = lintReport.issues.filter { $0.ruleID.hasPrefix("drift.") }.count

        return BranchReadinessReport(
            branchName: branchName,
            displayTitle: displayTitle,
            baseBranch: baseBranch,
            aheadCount: ahead,
            behindCount: behind,
            changedFiles: changed,
            openReviewCount: openReviews,
            resolvedReviewCount: resolvedReviews,
            lintErrorCount: lintReport.errorCount,
            lintWarningCount: lintReport.warningCount,
            driftIssueCount: driftCount,
            lintIssues: lintReport.issues
        )
    }

    public static func generatePRSummaryMarkdown(report: BranchReadinessReport) -> String {
        var lines: [String] = []
        lines.append("# \(report.displayTitle)")
        lines.append("")
        lines.append("- **Branch:** `\(report.branchName)` → `\(report.baseBranch)`")
        lines.append("- **Commits:** +\(report.aheadCount) ahead / -\(report.behindCount) behind")
        lines.append("- **Changed Files:** \(report.changedFiles.count)")
        lines.append("")
        lines.append("## Readiness Checklist")
        lines.append("- [\(report.openReviewCount == 0 ? "x" : " ")] Open review comments: \(report.openReviewCount) open (\(report.resolvedReviewCount) resolved)")
        lines.append("- [\(report.lintErrorCount == 0 ? "x" : " ")] Workspace lint errors: \(report.lintErrorCount) (\(report.lintWarningCount) warning(s))")
        lines.append("- [\(report.driftIssueCount == 0 ? "x" : " ")] Cross-artifact drift warnings: \(report.driftIssueCount)")
        lines.append("- [\(report.behindCount == 0 ? "x" : " ")] Up to date with `\(report.baseBranch)`: \(report.behindCount == 0 ? "Yes" : "Behind by \(report.behindCount) commit(s)")")
        lines.append("")

        if !report.changedFiles.isEmpty {
            lines.append("## Changed Artifacts")
            let grouped = Dictionary(grouping: report.changedFiles) { change -> String in
                let ext = (change.relativePath as NSString).pathExtension.lowercased()
                switch ext {
                case "md", "markdown": return "Specifications & Docs"
                case "puml", "pu", "mmd", "mermaid", "bpmn", "drawio", "likec4": return "Diagrams"
                case "sql", "dbml": return "Database Schemas"
                case "yaml", "yml", "json": return "Contracts & Config"
                default: return "Other"
                }
            }
            for section in ["Specifications & Docs", "Diagrams", "Database Schemas", "Contracts & Config", "Other"] {
                guard let group = grouped[section], !group.isEmpty else { continue }
                lines.append("")
                lines.append("### \(section)")
                for item in group.sorted(by: { $0.relativePath < $1.relativePath }) {
                    lines.append("- `[\(item.status.rawValue)]` `\(item.relativePath)`")
                }
            }
        }

        if !report.lintIssues.isEmpty {
            lines.append("")
            lines.append("## Notable Diagnostics")
            for issue in report.lintIssues.prefix(20) {
                lines.append("- **[\(issue.severity.rawValue.uppercased())]** `\(issue.relativePath):\(issue.line)` (`\(issue.ruleID)`) — \(issue.message)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func generateHandoffHTML(report: BranchReadinessReport, repoRootURL: URL) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }

        let formatter = ISO8601DateFormatter()
        let timestamp = formatter.string(from: Date())

        var filesHTML = ""
        for item in report.changedFiles.sorted(by: { $0.relativePath < $1.relativePath }) {
            let fileURL = repoRootURL.appendingPathComponent(item.relativePath)
            let ext = fileURL.pathExtension.lowercased()
            let content = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
            let preview: String
            if content.isEmpty {
                preview = "<em>(deleted or unreadable)</em>"
            } else {
                let capped = content.count > 12_000 ? String(content.prefix(12_000)) + "\n…(truncated)" : content
                preview = "<pre><code>\(esc(capped))</code></pre>"
            }
            filesHTML += """
            <section class="artifact">
              <div class="artifact-head">
                <span class="status status-\(esc(item.status.rawValue.lowercased()))">\(esc(item.status.rawValue))</span>
                <strong>\(esc(item.relativePath))</strong>
                <span class="ext">\(esc(ext.uppercased()))</span>
              </div>
              \(preview)
            </section>
            """
        }

        var issuesHTML = ""
        if !report.lintIssues.isEmpty {
            issuesHTML = "<section><h2>Lint &amp; Drift Diagnostics</h2><ul>"
            for issue in report.lintIssues.prefix(40) {
                issuesHTML += "<li><strong>[\(esc(issue.severity.rawValue.uppercased()))]</strong> <code>\(esc(issue.relativePath)):\(issue.line)</code> (<code>\(esc(issue.ruleID))</code>) — \(esc(issue.message))</li>"
            }
            issuesHTML += "</ul></section>"
        }

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1.0" />
          <title>\(esc(report.displayTitle)) — Topograph Handoff</title>
          <style>
            body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; max-width: 980px; margin: 32px auto; padding: 0 24px; color: #1f2328; background: #fff; line-height: 1.5; }
            h1 { margin-bottom: 4px; }
            .subtitle { color: #57606a; font-size: 13px; margin-bottom: 20px; }
            .gates { display: grid; grid-template-columns: repeat(4, 1fr); gap: 12px; margin: 20px 0 28px; }
            .gate { border: 1px solid #d0d7de; border-radius: 8px; padding: 12px; background: #f6f8fa; }
            .gate .val { font-size: 22px; font-weight: 700; }
            .gate .lbl { font-size: 11px; color: #57606a; text-transform: uppercase; letter-spacing: 0.05em; }
            .ok { color: #1a7f37; }
            .warn { color: #9a6700; }
            .bad { color: #cf222e; }
            .artifact { border: 1px solid #d0d7de; border-radius: 8px; margin-bottom: 16px; overflow: hidden; }
            .artifact-head { display: flex; align-items: center; gap: 8px; padding: 8px 12px; background: #f6f8fa; border-bottom: 1px solid #d0d7de; font-size: 13px; }
            .ext { margin-left: auto; font-size: 10px; font-weight: 700; color: #57606a; }
            .status { font-size: 10px; font-weight: 700; padding: 2px 6px; border-radius: 4px; background: #ddf4ff; color: #0969da; }
            pre { margin: 0; padding: 12px; overflow-x: auto; font-size: 11.5px; line-height: 1.45; background: #ffffff; }
          </style>
        </head>
        <body>
          <h1>\(esc(report.displayTitle))</h1>
          <div class="subtitle">Branch <code>\(esc(report.branchName))</code> → <code>\(esc(report.baseBranch))</code> · +\(report.aheadCount)/-\(report.behindCount) commits · Generated \(esc(timestamp))</div>
          <div class="gates">
            <div class="gate"><div class="val">\(report.changedFiles.count)</div><div class="lbl">Changed Files</div></div>
            <div class="gate"><div class="val \(report.openReviewCount == 0 ? "ok" : "warn")">\(report.openReviewCount)</div><div class="lbl">Open Comments</div></div>
            <div class="gate"><div class="val \(report.lintErrorCount == 0 ? "ok" : "bad")">\(report.lintErrorCount)</div><div class="lbl">Lint Errors</div></div>
            <div class="gate"><div class="val \(report.driftIssueCount == 0 ? "ok" : "warn")">\(report.driftIssueCount)</div><div class="lbl">Drift Warnings</div></div>
          </div>
          \(issuesHTML)
          <h2>Changed Artifacts</h2>
          \(filesHTML.isEmpty ? "<p>No changed files relative to base branch.</p>" : filesHTML)
        </body>
        </html>
        """
    }
}
