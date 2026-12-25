import Foundation

public struct SecretRedactionResult: Sendable, Equatable {
    public let redacted: String
    public let redactionCount: Int

    public init(redacted: String, redactionCount: Int) {
        self.redacted = redacted
        self.redactionCount = redactionCount
    }
}

/// Best-effort deterministic secret redactor for agent transcripts, summaries, and exported bundles.
public enum SecretRedactor {
    private struct Rule {
        let regex: NSRegularExpression
        let replacement: String
    }

    private static let rules: [Rule] = {
        let defs: [(String, NSRegularExpression.Options, String)] = [
            // PEM private key blocks
            (
                "-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\\s\\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----",
                [],
                "[REDACTED_PRIVATE_KEY]"
            ),
            // Database connection strings with embedded password
            (
                "((?:postgres(?:ql)?|mysql|mariadb|mongodb(?:\\+srv)?|redis|amqp|mssql)://[^:\\s/'\"]+:)([^@\\s/'\"]+)(@)",
                [.caseInsensitive],
                "$1[REDACTED]$3"
            ),
            // Authorization Bearer / Basic headers
            (
                "(Authorization\\s*[:=]\\s*(?:Bearer|Basic)\\s+)([A-Za-z0-9._~+/=-]{8,})",
                [.caseInsensitive],
                "$1[REDACTED]"
            ),
            // Known provider API tokens
            ("\\bsk-ant-[A-Za-z0-9_-]{12,}\\b", [], "[REDACTED_ANTHROPIC_KEY]"),
            ("\\bsk-[A-Za-z0-9_-]{16,}\\b", [], "[REDACTED_API_KEY]"),
            ("\\bAIza[0-9A-Za-z_-]{20,}\\b", [], "[REDACTED_GOOGLE_KEY]"),
            ("\\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\\b", [], "[REDACTED_GITHUB_TOKEN]"),
            ("\\bgithub_pat_[A-Za-z0-9_]{20,}\\b", [], "[REDACTED_GITHUB_PAT]"),
            ("\\bglpat-[A-Za-z0-9_-]{16,}\\b", [], "[REDACTED_GITLAB_TOKEN]"),
            ("\\bAKIA[0-9A-Z]{16}\\b", [], "[REDACTED_AWS_KEY]"),
            ("\\bxox[baprs]-[0-9A-Za-z-]{10,}\\b", [], "[REDACTED_SLACK_TOKEN]"),
            // JWTs (3 dot-separated base64url segments starting with eyJ)
            ("\\beyJ[A-Za-z0-9_-]{10,}\\.eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{8,}\\b", [], "[REDACTED_JWT]"),
            // Key/value assignments for secrets/passwords/tokens in env, JSON, or query strings
            (
                "((?:\"|')?(?:api[_-]?key|access[_-]?token|auth[_-]?token|secret|client[_-]?secret|password|passwd|private[_-]?key)(?:\"|')?\\s*[:=]\\s*(?:\"|')?)([^\\s\"',;&}]{6,})",
                [.caseInsensitive],
                "$1[REDACTED]"
            )
        ]

        return defs.compactMap { pattern, options, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
                return nil
            }
            return Rule(regex: regex, replacement: replacement)
        }
    }()

    public static func redact(_ text: String) -> SecretRedactionResult {
        guard !text.isEmpty else {
            return SecretRedactionResult(redacted: "", redactionCount: 0)
        }
        var current = text
        var total = 0
        for rule in rules {
            let ns = current as NSString
            let range = NSRange(location: 0, length: ns.length)
            let matches = rule.regex.numberOfMatches(in: current, options: [], range: range)
            if matches > 0 {
                current = rule.regex.stringByReplacingMatches(
                    in: current,
                    options: [],
                    range: range,
                    withTemplate: rule.replacement
                )
                total += matches
            }
        }
        return SecretRedactionResult(redacted: current, redactionCount: total)
    }
}
