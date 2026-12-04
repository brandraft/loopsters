import LoopstersDesign
import SwiftUI

struct LoginSheetView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private enum Field { case username, password }
    @FocusState private var focused: Field?
    private var canSubmit: Bool {
        !isSubmitting && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Username or email", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focused = .password }
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .focused($focused, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { Task { await submit() } }
                } footer: {
                    Text("Accounts on lobste.rs are invite-only.")
                    Text("Your password is sent only to lobste.rs and never stored.")
                }
                .listRowBackground(theme.surfaceCard)
                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        Group {
                            if isSubmitting { ProgressView().tint(theme.paper) }
                            else { Text("Sign in") }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(theme.paper)
                        .background(theme.ink, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.45)
                    .listRowInsets(EdgeInsets())
                    if let errorMessage { Text(errorMessage) }
                }
                .listRowBackground(Color.clear)
            }
            .disabled(isSubmitting)
            .font(theme.body(18))
            .scrollContentBackground(.hidden)
            .background(theme.paper)
            .navigationTitle("Sign in to lobste.rs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isSubmitting) }
            }
        }
        .interactiveDismissDisabled(isSubmitting)
    }

    private func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        errorMessage = nil
        do {
            try await container.signIn(username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            password = ""
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
