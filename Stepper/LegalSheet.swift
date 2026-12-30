//
//  LegalSheet.swift
//  Stepper
//
//  Renders the static legal documents (Privacy Policy, Terms of Service,
//  Support) offline from bundled Markdown files in `Resources/Legal/`, with
//  a direct link to the authoritative hosted GitHub Pages version.
//

import SwiftUI

enum LegalSheetKind: String, Identifiable {
    case privacy
    case terms
    case support

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .privacy: return "settings.legal.privacyPolicy"
        case .terms: return "settings.legal.termsOfService"
        case .support: return "settings.legal.support"
        }
    }

    var resourceName: String {
        switch self {
        case .privacy: return "privacy-policy"
        case .terms: return "terms-of-service"
        case .support: return "support"
        }
    }

    var hostedURL: URL? {
        let path: String
        switch self {
        case .privacy: path = "privacy-policy.html"
        case .terms: path = "terms-of-service.html"
        case .support: path = "support.html"
        }
        return URL(string: "https://borisserzhanovich.github.io/Stepper/\(path)")
    }
}

struct LegalSheet: View {
    let kind: LegalSheetKind

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let url = kind.hostedURL {
                            Button {
                                openURL(url)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "safari")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(StepperPalette.coral)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("legal.openInBrowser")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(p.primaryText)
                                        Text(url.absoluteString)
                                            .font(.caption)
                                            .foregroundStyle(p.secondaryText)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(p.secondaryText)
                                }
                                .frame(minHeight: 44)
                                .stepperCard(cornerRadius: 18, padding: 14)
                            }
                            .buttonStyle(.plain)
                        }

                        Text(content)
                            .font(.body)
                            .foregroundStyle(p.primaryText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .stepperCard(cornerRadius: 20, padding: 18)
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle(Text(kind.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let url = kind.hostedURL {
                        Button {
                            openURL(url)
                        } label: {
                            Image(systemName: "safari")
                        }
                        .accessibilityLabel(Text("legal.openInBrowser"))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
        }
    }

    private var content: AttributedString {
        if let url = resolveBundledMarkdownURL(),
           let raw = try? String(contentsOf: url, encoding: .utf8) {
            let cleaned = stripYAMLFrontMatter(raw)
            if let attributed = try? AttributedString(
                markdown: cleaned,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            ) {
                return attributed
            }
            return AttributedString(cleaned)
        }

        let fallback = String(
            format: LocalizedUnits.localized(
                "legal.fallback",
                locale: locale,
                defaultValue: "Read the latest version at %@."
            ),
            kind.hostedURL?.absoluteString ?? "https://borisserzhanovich.github.io/Stepper/"
        )
        return AttributedString(fallback)
    }

    private func resolveBundledMarkdownURL() -> URL? {
        let candidateSubdirs: [String?] = ["Resources/Legal", "Legal", nil]
        for subdir in candidateSubdirs {
            if let url = Bundle.main.url(
                forResource: kind.resourceName,
                withExtension: "md",
                subdirectory: subdir
            ) {
                return url
            }
        }
        return nil
    }

    private func stripYAMLFrontMatter(_ text: String) -> String {
        guard text.hasPrefix("---") else { return text }
        let lines = text.components(separatedBy: .newlines)
        guard lines.count > 2 else { return text }
        for index in 1..<lines.count where lines[index].trimmingCharacters(in: .whitespaces) == "---" {
            return lines[(index + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
}
