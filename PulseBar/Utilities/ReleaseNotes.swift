import Foundation

/// Turns a GitHub release body into a short list of changes for the update window.
///
/// Release bodies are written by release.yml: a heading, a "Changes since" line, one
/// `- subject (abc1234)` bullet per commit, then a footer with install instructions.
enum ReleaseNotes {
    static func parse(_ body: String) -> [String] {
        let lines = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }

        let bullets = lines.compactMap { line -> String? in
            guard line.hasPrefix("- ") || line.hasPrefix("* ") else { return nil }
            return clean(String(line.dropFirst(2)))
        }

        // A body with bullets is a change list, even when every bullet is a merge commit.
        if !bullets.isEmpty {
            return bullets.filter { !$0.isEmpty && !isNoise($0) }
        }

        // Hand-written body without bullets: keep its plain sentences.
        return lines
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && $0 != "---" }
            .filter { !$0.hasPrefix("In PulseBar:") && !$0.hasPrefix("Changes since") && !$0.hasPrefix("Commits in this release") }
            .map(clean)
            .filter { !$0.isEmpty }
    }

    private static func clean(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"\s*\([0-9a-f]{7,40}\)$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func isNoise(_ text: String) -> Bool {
        text.hasPrefix("Merge pull request") || text.hasPrefix("Merge branch")
            || text == "No commit messages available for this range."
    }
}
