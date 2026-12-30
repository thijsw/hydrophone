import Foundation

/// Where this run keeps its account: the Keychain, except in Debug builds that
/// were started for a throwaway one. `HYDROPHONE_SCREENSHOT_SERVER/_USER/_PASS`
/// in the environment sign in to another server without disturbing the real
/// account, and `HYDROPHONE_SCREENSHOT_FRESH=1` starts without any.
func launchCredentialStore() -> CredentialStore {
    #if DEBUG
    let env = ProcessInfo.processInfo.environment
    // The app doubles as the unit tests' host: keep it off the user's real
    // server (and Keychain), so the suite is hermetic.
    if env["XCTestConfigurationFilePath"] != nil || env["HYDROPHONE_SCREENSHOT_FRESH"] == "1" {
        return InMemoryCredentialStore()
    }
    if let server = env["HYDROPHONE_SCREENSHOT_SERVER"],
       let url = URL(string: server),
       let user = env["HYDROPHONE_SCREENSHOT_USER"],
       let pass = env["HYDROPHONE_SCREENSHOT_PASS"] {
        return InMemoryCredentialStore(ServerCredentials(
            baseURL: url, username: user, secret: pass, authMethod: .tokenSalt))
    }
    #endif
    return KeychainCredentialStore()
}
