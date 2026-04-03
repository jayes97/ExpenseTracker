// Credentials are stored in Secrets.swift (gitignored).
// To set up: copy Config/Secrets.swift.example → Config/Secrets.swift and fill in your values.
enum AppSecrets {
    static let googleClientID: String    = Secrets.googleClientID
    static let googleRedirectURI: String = Secrets.googleRedirectURI
}
