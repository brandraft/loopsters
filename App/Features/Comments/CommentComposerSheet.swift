import LoopstersDesign
import LoopstersDomain
import SwiftUI

struct CommentComposerSheet: View {
    @Environment(\.loopstersTheme) private var theme
    let story: Story
    let parentComment: Comment?
    let context: CommentBlock?
    let onSubmitted: () -> Void
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editing: Bool
    @State private var draft = ""
    @State private var posting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(parentComment.map { "Replying to ~" + $0.author } ?? story.title)
                    .font(theme.body(16, italic: true))
                    .foregroundStyle(theme.inkSecondary)
                    .lineLimit(2)
                if let quote {
                    Text("“" + quote + "”")
                        .font(theme.body(16, italic: true))
                        .foregroundStyle(theme.inkSecondary)
                        .lineLimit(2)
                }
                TextEditor(text: $draft)
                    .focused($editing)
                    .onAppear { editing = true }
                    .accessibilityLabel("Comment")
                    .font(theme.body(19))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(theme.surfaceCard, in: RoundedRectangle(cornerRadius: 11))
                    .disabled(posting)
                if let errorMessage { Text(errorMessage) }
            }
            .padding()
            .background(theme.paper)
            .navigationTitle(parentComment == nil ? "Comment" : "Reply")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(posting) }
                ToolbarItem(placement: .confirmationAction) {
                    if posting { ProgressView() }
                    else { Button("Post") { Task { await submit() } }.disabled(bodyText.isEmpty) }
                }
            }
        }
        .interactiveDismissDisabled(posting)
    }

    private var quote: String? {
        guard let context else { return nil }
        switch context {
        case .codeBlock(let code): return code
        case .blockquote(let spans), .paragraph(let spans), .listItem(_, _, let spans):
            return spans.map { span in
                switch span {
                case .text(let text), .code(let text), .strong(let text), .emphasis(let text), .link(let text, _): text
                }
            }.joined()
        }
    }

    private var bodyText: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func submit() async {
        guard !posting, !bodyText.isEmpty else { return }
        posting = true
        defer { posting = false }
        errorMessage = nil
        do {
            try await container.submitComment(storyShortID: story.id, parentCommentShortID: parentComment?.id, body: draft)
            dismiss()
            onSubmitted()
        } catch { errorMessage = error.localizedDescription }
    }
}
