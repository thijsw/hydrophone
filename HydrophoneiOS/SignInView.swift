import SwiftUI

/// Shown until there is a server to play from, and when the account is being
/// changed.
struct SignInView: View {
    @Environment(ConnectionModel.self) private var connection
    @FocusState private var focus: Field?
    @State private var attempt: Task<Void, Never>?

    private enum Field { case server, username, secret }

    private var usesKey: Bool { connection.authMethod == .apiKey }
    private var isBusy: Bool { connection.state == .connecting }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Image("Logo").resizable().frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sign In to Your Server").font(.geist(30, .medium)).kerning(-0.6).foregroundStyle(.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Hydrophone plays music from Navidrome and other OpenSubsonic servers.")
                        .font(.geist(15)).foregroundStyle(.ink2)
                }
                form
                if case let .failed(message) = connection.state {
                    Text(message).font(.geist(15)).foregroundStyle(.danger)
                }
                Button(isBusy ? "Signing in…" : "Sign In", action: signIn)
                    .buttonStyle(PillButtonStyle(kind: .filled, isWide: true))
                    .disabled(isBusy || !connection.isFormComplete)
                others
            }
            .padding(.horizontal, 20).padding(.top, 72).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(.page)
    }

    private var form: some View {
        @Bindable var connection = connection
        return VStack(spacing: 0) {
            field("Address", .server) {
                TextField("Address", text: $connection.serverAddress, prompt: Text(verbatim: "music.example.com"))
                    .keyboardType(.URL)
                    .textContentType(.URL)
            }
            if !usesKey {
                line
                field("Username", .username) {
                    TextField("Username", text: $connection.username, prompt: Text("Required"))
                        .textContentType(.username)
                }
            }
            line
            field(usesKey ? "API Key" : "Password", .secret) {
                SecureField(usesKey ? "API Key" : "Password", text: $connection.secret, prompt: Text("Required"))
                    .textContentType(.password)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .background(.hover, in: RoundedRectangle(cornerRadius: 22))
        .disabled(isBusy)
    }

    private var line: some View { Rectangle().fill(.hairline).frame(height: 1).padding(.leading, 16) }

    private func field(_ label: String, _ field: Field, @ViewBuilder input: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text(label).frame(minWidth: 92, alignment: .leading).accessibilityHidden(true)
            input()
                .focused($focus, equals: field)
                .submitLabel(field == .secret ? .go : .next)
                .onSubmit { advance(from: field) }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(.rect)
        .onTapGesture { focus = field }
    }

    private var others: some View {
        VStack(spacing: 20) {
            Button(usesKey ? "Use a Password" : "Use an API Key", action: connection.toggleAuthMethod)
                .disabled(isBusy)
            if isBusy {
                // A mistyped address can take a minute to give up.
                Button("Stop") { attempt?.cancel() }
            } else if connection.isConfigured {
                Button("Cancel") { Task { await connection.cancelSignIn() } }
            } else {
                // A way in for the curious (and App Review).
                Button("Try the Demo Server") {
                    connection.useDemo()
                    signIn()
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func advance(from field: Field) {
        switch field {
        case .server: focus = usesKey ? .secret : .username
        case .username: focus = .secret
        case .secret: if connection.isFormComplete { signIn() }
        }
    }

    private func signIn() {
        focus = nil
        attempt = Task { await connection.signIn() }
    }
}
