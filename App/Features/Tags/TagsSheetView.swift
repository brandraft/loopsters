import LoopstersDesign
import SwiftUI

struct TagsSheetView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    let select: (String) -> Void

    static let popular = ["rust", "networking", "c", "databases", "security", "compilers",
                          "ios", "swift", "design", "programming", "linux", "freebsd"]

    static func normalize(_ text: String) -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased().trimmingPrefix("#")
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_+".contains($0)) })
        else { return "" }
        return String(name)
    }

    var body: some View {
        let searchedTag = Self.normalize(search)
        let pinned = matching(container.pinnedTags)
        let popular = matching(Self.popular).filter { !pinned.contains($0) }
        NavigationStack {
            List {
                if !searchedTag.isEmpty, !pinned.contains(searchedTag), !popular.contains(searchedTag) {
                    Section { tagButton(searchedTag) }
                }
                if !pinned.isEmpty {
                    Section("Pinned") {
                        ForEach(pinned, id: \.self) { tagButton($0) }
                    }
                }
                if !popular.isEmpty {
                    Section("Popular") {
                        ForEach(popular, id: \.self) { tagButton($0) }
                    }
                }
            }
            .font(theme.body(18))
            .scrollContentBackground(.hidden)
            .background(theme.paper)
            .navigationTitle("Tags")
            .searchable(text: $search, prompt: "Search tags")
            .onSubmit(of: .search) {
                let tag = Self.normalize(search)
                if !tag.isEmpty { choose(tag) }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func matching(_ tags: [String]) -> [String] {
        guard !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return tags }
        let tag = Self.normalize(search)
        return tag.isEmpty ? [] : tags.filter { $0.contains(tag) }
    }

    private func tagButton(_ tag: String) -> some View {
        Button("#" + tag) { choose(tag) }
            .listRowBackground(theme.surfaceCard)
    }

    private func choose(_ tag: String) {
        select(tag)
        dismiss()
    }
}
