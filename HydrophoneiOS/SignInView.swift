import SwiftUI

/// The way in: the server's address and an account on it.
struct SignInView: View {
    @Environment(ConnectionModel.self) private var connection

    var body: some View {
        @Bindable var connection = connection
        Form {
            Section("Server") {
                TextField("Address", text: $connection.serverAddress)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                TextField("Username", text: $connection.username)
                    .textContentType(.username)
                SecureField("Password", text: $connection.secret)
                    .textContentType(.password)
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            Section {
                Button("Sign In") { Task { await connection.signIn() } }
                    .disabled(connection.state == .connecting)
            } footer: {
                if case let .failed(message) = connection.state { Text(message) }
            }
        }
    }
}
