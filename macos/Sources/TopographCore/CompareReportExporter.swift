import Foundation

public enum CompareReportExporter {
    public static func toMarkdown(
        report: DiagramDiffReport,
        baseLabel: String,
        targetLabel: String,
        migrationSQL: String? = nil
    ) -> String {
        var lines: [String] = []
        lines.append("# Compare Report: \(baseLabel) → \(targetLabel)")
        lines.append("")
        lines.append("- **Format:** \(report.format.displayName)")
        lines.append("- **Strategy:** \(report.strategy.displayName)")
        lines.append("- **Summary:** +\(report.counts.added) added · −\(report.counts.removed) removed · ~\(report.counts.modified) modified · ↔\(report.counts.moved) moved · \(report.counts.unchanged) unchanged")
        if !report.warnings.isEmpty {
            lines.append("")
            lines.append("## Warnings")
            for w in report.warnings {
                lines.append("- \(w)")
            }
        }
        lines.append("")
        lines.append("## Changes")
        if report.items.isEmpty {
            lines.append("_No structural differences detected._")
        } else {
            lines.append("| Change | Type | Element | Summary |")
            lines.append("|---|---|---|---|")
            for item in report.items {
                let lbl = item.label.replacingOccurrences(of: "|", with: "\\|")
                let sum = item.summary.replacingOccurrences(of: "|", with: "\\|")
                lines.append("| `\(item.kind.badgeSymbol)` \(item.kind.displayTitle) | \(item.elementType) | \(lbl) | \(sum) |")
            }
        }
        if let sql = migrationSQL?.trimmingCharacters(in: .whitespacesAndNewlines), !sql.isEmpty {
            lines.append("")
            lines.append("## Generated SQL Migration")
            lines.append("```sql")
            lines.append(sql)
            lines.append("```")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func toHTML(
        report: DiagramDiffReport,
        baseLabel: String,
        targetLabel: String,
        migrationSQL: String? = nil
    ) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        let rows = report.items.map { item -> String in
            let color: String = {
                switch item.kind {
                case .added: return "#16a34a"
                case .removed: return "#dc2626"
                case .modified: return "#d97706"
                case .moved: return "#2563eb"
                }
            }()
            return "<tr><td style=\"color:\(color);font-weight:600;white-space:nowrap;\">\(esc(item.kind.badgeSymbol)) \(esc(item.kind.displayTitle))</td><td>\(esc(item.elementType))</td><td><code>\(esc(item.label))</code></td><td>\(esc(item.summary))</td></tr>"
        }.joined(separator: "\n")

        let sqlBlock: String = {
            guard let sql = migrationSQL?.trimmingCharacters(in: .whitespacesAndNewlines), !sql.isEmpty else { return "" }
            return "<h2>Generated SQL Migration</h2><pre><code>\(esc(sql))</code></pre>"
        }()

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8" />
        <title>Compare Report: \(esc(baseLabel)) → \(esc(targetLabel))</title>
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; max-width: 960px; margin: 28px auto; padding: 0 24px; color: #1f2328; line-height: 1.5; }
          h1 { font-size: 20px; border-bottom: 1px solid #d0d7de; padding-bottom: 8px; }
          .stats { display: flex; gap: 10px; margin: 14px 0 18px; font-size: 13px; }
          .pill { padding: 3px 10px; border-radius: 999px; background: #f3f4f6; border: 1px solid #d0d7de; font-weight: 600; }
          table { width: 100%; border-collapse: collapse; margin-top: 8px; }
          th, td { border: 1px solid #d0d7de; padding: 7px 10px; text-align: left; font-size: 13px; }
          th { background: #f6f8fa; }
          pre { background: #f6f8fa; border: 1px solid #d0d7de; border-radius: 8px; padding: 12px; overflow-x: auto; font-size: 12px; }
        </style>
        </head>
        <body>
          <h1>Compare Report: \(esc(baseLabel)) → \(esc(targetLabel))</h1>
          <div class="stats">
            <span class="pill">\(esc(report.format.displayName))</span>
            <span class="pill" style="color:#16a34a;">+\(report.counts.added) Added</span>
            <span class="pill" style="color:#dc2626;">−\(report.counts.removed) Removed</span>
            <span class="pill" style="color:#d97706;">~\(report.counts.modified) Modified</span>
            <span class="pill" style="color:#2563eb;">↔\(report.counts.moved) Moved</span>
          </div>
          \(report.items.isEmpty ? "<p><em>No structural differences detected.</em></p>" : "<table><thead><tr><th>Change</th><th>Type</th><th>Element</th><th>Summary</th></tr></thead><tbody>\(rows)</tbody></table>")
          \(sqlBlock)
        </body>
        </html>
        """
    }
}
