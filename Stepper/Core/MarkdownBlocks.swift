//
//  MarkdownBlocks.swift
//  Stepper
//
//  Pure-Swift block Markdown parser and native SwiftUI renderer for offline
//  legal documents and AI Coach replies. Parses headings (`#`, `##`, `###`),
//  bullet & numbered lists, horizontal dividers (`---`), and inline Markdown
//  (`**bold**`, `*italic*`, `` `code` ``, `[links](url)`) via `AttributedString`
//  with safe plain-text fallback so raw syntax tokens never leak into UI.
//

import SwiftUI

nonisolated enum MarkdownBlock: Identifiable, Equatable, Sendable {
    case heading(id: Int, level: Int, text: String)
    case bullet(id: Int, text: String)
    case numbered(id: Int, index: String, text: String)
    case divider(id: Int)
    case paragraph(id: Int, text: String)

    var id: Int {
        switch self {
        case .heading(let id, _, _): return id
        case .bullet(let id, _): return id
        case .numbered(let id, _, _): return id
        case .divider(let id): return id
        case .paragraph(let id, _): return id
        }
    }
}

nonisolated enum MarkdownBlocksParser: Sendable {
    /// Strips leading YAML front matter (`--- ... ---`) if present.
    static func stripYAMLFrontMatter(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("---") else { return text }
        let lines = trimmed.components(separatedBy: .newlines)
        guard lines.count > 2, lines[0].trimmingCharacters(in: .whitespaces) == "---" else {
            return text
        }
        for idx in 1..<lines.count where lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
            return lines[(idx + 1)...]
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    /// Parses Markdown source into semantic display blocks.
    static func parse(_ source: String) -> [MarkdownBlock] {
        let cleaned = stripYAMLFrontMatter(source)
        let lines = cleaned.components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var paragraphBuffer: [String] = []
        var nextID = 0

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            paragraphBuffer.removeAll(keepingCapacity: true)
            if !joined.isEmpty {
                blocks.append(.paragraph(id: nextID, text: joined))
                nextID += 1
            }
        }

        for rawLine in lines {
            let hasHardBreak = rawLine.hasSuffix("  ")
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if isHorizontalRule(trimmed) {
                flushParagraph()
                blocks.append(.divider(id: nextID))
                nextID += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(id: nextID, level: heading.level, text: heading.text))
                nextID += 1
                continue
            }

            if let bulletText = parseBullet(trimmed) {
                flushParagraph()
                blocks.append(.bullet(id: nextID, text: bulletText))
                nextID += 1
                continue
            }

            if let numbered = parseNumbered(trimmed) {
                flushParagraph()
                blocks.append(.numbered(id: nextID, index: numbered.index, text: numbered.text))
                nextID += 1
                continue
            }

            let separator = paragraphBuffer.isEmpty ? "" : (paragraphBuffer.last?.hasSuffix("\n") == true ? "" : " ")
            paragraphBuffer.append("\(separator)\(trimmed)\(hasHardBreak ? "\n" : "")")
        }

        flushParagraph()
        return blocks
    }

    /// Parses inline Markdown safely, falling back to plain `AttributedString` on malformed input.
    static func inlineAttributed(_ text: String) -> AttributedString {
        if let parsed = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return parsed
        }
        return AttributedString(text)
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        let chars = Set(compact)
        return chars.count == 1 && (chars.contains("-") || chars.contains("*") || chars.contains("_"))
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var hashes = 0
        for ch in line {
            if ch == "#" {
                hashes += 1
            } else {
                break
            }
        }
        guard (1...6).contains(hashes) else { return nil }
        let restIndex = line.index(line.startIndex, offsetBy: hashes)
        guard restIndex < line.endIndex, line[restIndex] == " " else { return nil }
        let title = line[restIndex...].trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return (min(hashes, 3), title)
    }

    private static func parseBullet(_ line: String) -> String? {
        for prefix in ["- ", "* ", "• "] where line.hasPrefix(prefix) {
            let content = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            return content.isEmpty ? nil : content
        }
        return nil
    }

    private static func parseNumbered(_ line: String) -> (index: String, text: String)? {
        var digitCount = 0
        for ch in line {
            if ch.isNumber {
                digitCount += 1
            } else {
                break
            }
        }
        guard digitCount > 0, digitCount <= 3 else { return nil }
        let dotIndex = line.index(line.startIndex, offsetBy: digitCount)
        guard dotIndex < line.endIndex, line[dotIndex] == "." else { return nil }
        let spaceIndex = line.index(after: dotIndex)
        guard spaceIndex < line.endIndex, line[spaceIndex] == " " else { return nil }
        let numberLabel = String(line[..<spaceIndex])
        let content = line[spaceIndex...].trimmingCharacters(in: .whitespaces)
        guard !content.isEmpty else { return nil }
        return (numberLabel, content)
    }
}

struct MarkdownDocumentView: View {
    let blocks: [MarkdownBlock]
    var compact: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            ForEach(blocks) { block in
                blockView(block, palette: p)
            }
        }
        .tint(StepperPalette.coral)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock, palette p: StepperPalette) -> some View {
        switch block {
        case .heading(_, let level, let text):
            Text(MarkdownBlocksParser.inlineAttributed(text))
                .font(headingFont(for: level))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .padding(.top, level == 1 ? 0 : (compact ? 4 : 8))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

        case .bullet(_, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•")
                    .font((compact ? Font.callout : Font.body).weight(.bold))
                    .foregroundStyle(StepperPalette.coral)
                    .accessibilityHidden(true)
                Text(MarkdownBlocksParser.inlineAttributed(text))
                    .font(compact ? .callout : .body)
                    .foregroundStyle(p.primaryText)
                    .lineSpacing(compact ? 2 : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, compact ? 2 : 4)

        case .numbered(_, let index, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(index)
                    .font((compact ? Font.callout : Font.body).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(StepperPalette.coral)
                Text(MarkdownBlocksParser.inlineAttributed(text))
                    .font(compact ? .callout : .body)
                    .foregroundStyle(p.primaryText)
                    .lineSpacing(compact ? 2 : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, compact ? 2 : 4)

        case .divider:
            Divider()
                .overlay(p.cardBorder)
                .padding(.vertical, compact ? 2 : 6)

        case .paragraph(_, let text):
            Text(MarkdownBlocksParser.inlineAttributed(text))
                .font(compact ? .callout : .body)
                .foregroundStyle(p.primaryText)
                .lineSpacing(compact ? 2 : 3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: return compact ? .headline.weight(.bold) : .title2.weight(.heavy)
        case 2: return compact ? .subheadline.weight(.bold) : .headline.weight(.bold)
        default: return .subheadline.weight(.bold)
        }
    }
}
