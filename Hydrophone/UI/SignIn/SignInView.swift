import SwiftUI

/// Fills the main window until there is a server to play from, and when the
/// account is being changed.
struct SignInView: View {
    @Environment(ConnectionModel.self) private var connection
    @FocusState private var focus: Field?
    @State private var attempt: Task<Void, Never>?

    private enum Field { case server, username, secret }

    private var usesKey: Bool { connection.authMethod == .apiKey }
    private var isBusy: Bool { connection.state == .connecting }
    private var isComplete: Bool {
        !connection.serverAddress.isEmpty && !connection.secret.isEmpty
            && (usesKey || !connection.username.isEmpty)
    }

    var body: some View {
        @Bindable var connection = connection
        VStack(alignment: .leading, spacing: 16) {
            Text("Hydrophone")
                .font(.geist(32, .medium)).kerning(-1.2).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 12)

            if case let .failed(message) = connection.state {
                Text(message).foregroundStyle(.danger).fixedSize(horizontal: false, vertical: true)
            }

            field("Server", .server) {
                TextField("Server", text: $connection.serverAddress, prompt: Text("music.example.com"))
                    .textContentType(.URL)
            }
            if !usesKey {
                field("Username", .username) {
                    TextField("Username", text: $connection.username, prompt: Text(""))
                        .textContentType(.username)
                }
            }
            field(usesKey ? "API key" : "Password", .secret) {
                SecureField(usesKey ? "API key" : "Password", text: $connection.secret, prompt: Text(""))
                    .textContentType(.password)
            }

            Button(isBusy ? "Signing in…" : "Sign In", action: signIn)
                .buttonStyle(PillButtonStyle(kind: .filled, isWide: true))
                .keyboardShortcut(.defaultAction)
                .disabled(isBusy || !isComplete)
                .padding(.top, 4)

            Text("Your \(usesKey ? "API key" : "password") is kept in this Mac’s keychain.")
                .font(.geist(12)).foregroundStyle(.ink2)

            HStack(spacing: 16) {
                Button(usesKey ? "Use a password" : "Use an API key") {
                    connection.authMethod = usesKey ? .tokenSalt : .apiKey
                    connection.secret = ""
                }
                .disabled(isBusy)
                Spacer()
                if isBusy {
                    // A mistyped address can take a minute to give up.
                    Button("Stop") { attempt?.cancel() }
                        .keyboardShortcut(.cancelAction)
                } else if connection.isConfigured {
                    Button("Cancel") { Task { await connection.cancelSignIn() } }
                        .keyboardShortcut(.cancelAction)
                } else {
                    // A way in for the curious (and App Review).
                    Button("Try the demo server", action: useDemo)
                }
            }
            .buttonStyle(.link)
        }
        .font(.geist(13))
        .frame(width: 304)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.page.ignoresSafeArea() }
        .toolbarBackground(.hidden, for: .windowToolbar)
        // At first, and again after an attempt that failed.
        .task(id: isBusy) {
            if !isBusy { focus = connection.serverAddress.isEmpty ? .server : .secret }
        }
    }

    private func field(_ label: String, _ field: Field, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.geist(13, .medium)).foregroundStyle(.ink)
                .accessibilityHidden(true)
            input()
                .textFieldStyle(.plain)
                .font(.geist(14))
                .focused($focus, equals: field)
                .accessibilityLabel(label)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(.raised, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(focus == field ? Color.accentColor : .outline.opacity(0.5),
                                      lineWidth: focus == field ? 2 : 1)
                }
                .contentShape(Rectangle())
                .onTapGesture { focus = field }
        }
        .disabled(isBusy)
    }

    private func signIn() { attempt = Task { await connection.signIn() } }

    private func useDemo() {
        connection.serverAddress = "https://demo.navidrome.org"
        connection.authMethod = .tokenSalt
        connection.username = "demo"
        connection.secret = "demo"
        signIn()
    }
}
