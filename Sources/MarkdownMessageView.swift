import SwiftUI
import UIKit

/// Renders assistant/user text as lightweight Markdown: prose runs use SwiftUI's
/// inline Markdown, fenced ``` blocks render as scrollable monospaced code with
/// a copy button. Good enough for chat without pulling in a Markdown dependency.
struct MarkdownMessageView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(MarkdownBlock.parse(text)) { block in
                switch block.kind {
                case .text:
                    Text(Self.inlineMarkdown(block.content))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                case .code(let language):
                    CodeBlockView(code: block.content, language: language)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func inlineMarkdown(_ s: String) -> AttributedString {
        (try? AttributedString(
            markdown: s,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(s)
    }
}

struct MarkdownBlock: Identifiable {
    enum Kind: Equatable {
        case text
        case code(language: String?)
    }

    let id = UUID()
    let kind: Kind
    let content: String

    static func parse(_ s: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = s.components(separatedBy: "\n")
        var textBuffer: [String] = []
        var i = 0

        func flushText() {
            let joined = textBuffer.joined(separator: "\n")
            if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(MarkdownBlock(kind: .text, content: joined))
            }
            textBuffer.removeAll()
        }

        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                flushText()
                let fence = line.trimmingCharacters(in: .whitespaces)
                let lang = String(fence.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count,
                      !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 } // consume closing fence
                blocks.append(MarkdownBlock(
                    kind: .code(language: lang.isEmpty ? nil : lang),
                    content: code.joined(separator: "\n")
                ))
            } else {
                textBuffer.append(line)
                i += 1
            }
        }
        flushText()

        // A message that is pure whitespace still needs *something* to show.
        if blocks.isEmpty {
            blocks.append(MarkdownBlock(kind: .text, content: s))
        }
        return blocks
    }
}

private struct CodeBlockView: View {
    let code: String
    let language: String?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language?.uppercased() ?? "CODE")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                } label: {
                    Label(copied ? "Copied" : "Copy",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider()

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
            }
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
