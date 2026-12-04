import LoopstersData
import LoopstersDesign
import LoopstersDomain
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIcon = UIApplication.shared.alternateIconName
    @State private var changingIcon = false
    @State private var actionError: String?
    @State private var accountSheet: AccountSheet?

    private enum AccountSheet: Identifiable {
        case login, profile(String)
        var id: String {
            switch self {
            case .login: "login"
            case .profile(let name): "profile/" + name
            }
        }
    }

    var body: some View {
        @Bindable var settings = container
        NavigationStack {
            List {
                Section("Appearance") {
                    if UIApplication.shared.supportsAlternateIcons {
                        NavigationLink {
                            List(AppIcon.allCases, id: \.self) { icon in
                                Button {
                                    Task { await changeIcon(to: icon) }
                                } label: {
                                    HStack {
                                        icon.preview
                                        Text(icon.rawValue)
                                        Spacer()
                                        if selectedIcon == icon.alternateName {
                                            Image(systemName: "checkmark").accessibilityHidden(true)
                                        }
                                    }
                                }
                                .disabled(changingIcon)
                                .accessibilityAddTraits(selectedIcon == icon.alternateName ? .isSelected : [])
                                .listRowBackground(theme.surfaceCard)
                            }
                            .font(theme.body(18))
                            .scrollContentBackground(.hidden)
                            .background(theme.paper)
                            .navigationTitle("App Icon")
                            .actionError($actionError)
                        } label: {
                            LabeledContent("App Icon") {
                                let icon = AppIcon.allCases.first { $0.alternateName == selectedIcon } ?? .classic
                                HStack {
                                    icon.preview
                                    Text(icon.rawValue)
                                }
                            }
                        }
                    }
                    Picker("Theme", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                    }
                    NavigationLink {
                        List {
                            Picker("Color Palette", selection: $settings.colorPalette) {
                                ForEach(ColorPalette.allCases) { palette in
                                    paletteOption(palette).tag(palette)
                                }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                            .listRowBackground(theme.surfaceCard)
                        }
                        .font(theme.body(18))
                        .scrollContentBackground(.hidden)
                        .background(theme.paper)
                        .navigationTitle("Color Palette")
                    } label: {
                        LabeledContent("Color Palette") { paletteOption(settings.colorPalette) }
                    }
                    NavigationLink {
                        List {
                            Picker("Accent", selection: $settings.accentPalette) {
                                ForEach(AccentPalette.allCases) { accent in
                                    accentOption(accent).tag(accent)
                                }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                            .listRowBackground(theme.surfaceCard)
                        }
                        .font(theme.body(18))
                        .scrollContentBackground(.hidden)
                        .background(theme.paper)
                        .navigationTitle("Accent")
                    } label: {
                        LabeledContent("Accent") { accentOption(settings.accentPalette) }
                    }
                }
                .listRowBackground(theme.surfaceCard)
                Section("Reading") {
                    Picker("Font", selection: $settings.fontFamily) {
                        ForEach(ReadingFontFamily.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Text Size", selection: $settings.textSize) {
                        ForEach(ReadingTextSize.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Default story tap", selection: $settings.storyTapAction) {
                        ForEach(StoryTapAction.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Dim read stories", isOn: $settings.dimReadStories)
                        .tint(theme.toggleTint)
                    Toggle("Show site icons", isOn: $settings.showSiteIcons)
                        .tint(theme.toggleTint)
                    Toggle("Open links in Reader", isOn: Binding(get: { container.openInReaderMode }, set: container.setOpenInReaderMode))
                        .tint(theme.toggleTint)
                }
                .listRowBackground(theme.surfaceCard)
                Section("Sync") {
                    Toggle("iCloud sync", isOn: Binding(get: { container.iCloudSyncEnabled }, set: container.setICloudSyncEnabled))
                        .tint(theme.toggleTint)
                }
                .listRowBackground(theme.surfaceCard)
                Section("Tags & Filters") {
                    NavigationLink("Pinned tags") { FilterEditor(title: "Pinned tags", kind: .tag, values: $settings.pinnedTags) }
                    NavigationLink("Muted tags") { FilterEditor(title: "Muted tags", kind: .tag, values: $settings.mutedTags) }
                    NavigationLink("Muted domains") {
                        FilterEditor(title: "Muted domains", kind: .domain,
                                     values: Binding(get: { container.mutedDomains }, set: container.setMutedDomains))
                    }
                    NavigationLink("Muted users") {
                        FilterEditor(title: "Muted users", kind: .user,
                                     values: Binding(get: { container.mutedUsers }, set: container.setMutedUsers))
                    }
                }
                .listRowBackground(theme.surfaceCard)
                Section("Account") {
                    if let session = container.authSession {
                        Button("~" + session.username) { accountSheet = .profile(session.username) }
                        Link("Manage account on lobste.rs", destination: URL(string: "https://lobste.rs/settings")!)
                        Button("Sign out") { Task { await container.signOut() } }
                    } else {
                        Button("Sign in to lobste.rs") { accountSheet = .login }
                        Link(destination: URL(string: "https://lobste.rs")!) {
                            HStack { Text("Open lobste.rs"); Spacer(); Image(systemName: "arrow.up.right") }
                        }
                    }
                }
                .listRowBackground(theme.surfaceCard)
                Section {
                    NavigationLink("About") { AboutView() }
                }
                .listRowBackground(theme.surfaceCard)
            }
            .listStyle(.insetGrouped)
            .font(theme.body(18))
            .scrollContentBackground(.hidden)
            .background(theme.paper)
            .navigationTitle("Settings")
            .sheet(item: $accountSheet) { destination in
                switch destination {
                case .login: LoginSheetView()
                case .profile(let name): UserProfileSheetView(username: name)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
    private func changeIcon(to icon: AppIcon) async {
        guard !changingIcon, selectedIcon != icon.alternateName else { return }
        changingIcon = true
        defer { changingIcon = false }
        do {
            try await UIApplication.shared.setAlternateIconName(icon.alternateName)
            selectedIcon = UIApplication.shared.alternateIconName
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func paletteOption(_ palette: ColorPalette) -> some View {
        var preview = theme
        preview.colorPalette = palette
        return HStack {
            HStack(spacing: 0) {
                ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
                    Capsule().fill(preview.ink)
                        .frame(width: 10, height: 3)
                        .frame(width: 20, height: 24)
                        .background(preview.paper)
                        .environment(\.colorScheme, scheme)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(theme.ruleStrong, lineWidth: 0.75) }
            Text(palette.title)
        }
    }

    private func accentOption(_ accent: AccentPalette) -> some View {
        var preview = theme
        preview.accentPalette = accent
        return HStack {
            Circle().fill(preview.accentTint).frame(width: 12, height: 12)
            Text(accent.title)
        }
    }

}

private enum AppIcon: String, CaseIterable {
    case classic = "Classic", bookcloth = "Bookcloth", pure = "Pure", coral = "Coral"

    var alternateName: String? { self == .classic ? nil : "AppIcon" + rawValue }

    var preview: some View {
        Image("IconPreview" + rawValue)
            .resizable()
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

private struct FilterEditor: View {
    @Environment(\.loopstersTheme) private var theme
    enum Kind {
        case tag, domain, user

        var prompt: String {
            switch self {
            case .tag: "Tag name"
            case .domain: "Domain"
            case .user: "Username"
            }
        }

        var prefix: String {
            switch self {
            case .tag: "#"
            case .domain: ""
            case .user: "~"
            }
        }
    }

    let title: String
    let kind: Kind
    @Binding var values: [String]
    @State private var entry = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField(kind.prompt, text: $entry)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                    Button("Add", action: add).disabled(!canAdd)
                }
            }
            .listRowBackground(theme.surfaceCard)
            Section {
                ForEach(values, id: \.self) { Text(kind.prefix + $0) }
                    .onDelete { values.remove(atOffsets: $0) }
            }
            .listRowBackground(theme.surfaceCard)
        }
        .navigationTitle(title)
        .toolbar { EditButton() }
        .scrollContentBackground(.hidden)
        .background(theme.paper)
        .font(theme.body(18))
    }

    private var normalized: String {
        let entry = entry.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch kind {
        case .tag: return TagsSheetView.normalize(entry)
        case .user: return String(entry.trimmingPrefix("~"))
        case .domain: return UserDefaultsSettingsStore.normalizeDomain(entry)
        }
    }
    private var canAdd: Bool { !normalized.isEmpty && !values.contains(normalized) }

    private func add() {
        guard canAdd else { return }
        values.append(normalized)
        entry = ""
    }
}

struct AboutView: View {
    @Environment(\.loopstersTheme) private var theme

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    ClawFramedMark(size: 96, showStem: false).accessibilityHidden(true)
                    Text("loopsters").font(theme.display(38))
                    Text(AppContainer.version).monospacedDigit()
                    Text("Unofficial client, not affiliated with lobste.rs.")
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            }
            .listRowBackground(theme.paper)
            Section {
                Link("Privacy Policy", destination: URL(string: "https://github.com/brandraft/loopsters/blob/main/PRIVACY.md")!)
                Link("Source Code", destination: URL(string: "https://github.com/brandraft/loopsters")!)
                NavigationLink("Acknowledgements") { FontAcknowledgements() }
                Link("Contact", destination: URL(string: "https://brandraft.dev")!)
            }
            .listRowBackground(theme.surfaceCard)
        }
        .scrollContentBackground(.hidden)
        .background(theme.paper)
        .navigationTitle("About")
    }
}

private struct FontAcknowledgements: View {
    @Environment(\.loopstersTheme) private var theme
    private let fonts = [
        ("IBM Plex Mono", "OFL-IBMPlexMono"),
        ("Instrument Serif", "OFL-InstrumentSerif"),
        ("Newsreader", "OFL-Newsreader")
    ]

    var body: some View {
        List {
            ForEach(fonts, id: \.0) { name, resource in
                if let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
                   let notice = try? String(contentsOf: url, encoding: .utf8) {
                    Section(name) {
                        Text(verbatim: notice)
                            .font(.body)
                            .textSelection(.enabled)
                            .listRowBackground(theme.surfaceCard)
                    }
                }
            }
        }
        .font(theme.body(18))
        .scrollContentBackground(.hidden)
        .background(theme.paper)
        .navigationTitle("Acknowledgements")
    }
}
