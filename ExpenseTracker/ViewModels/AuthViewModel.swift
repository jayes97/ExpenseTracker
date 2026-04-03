import AuthenticationServices
import Combine
import Foundation
import SwiftUI

@MainActor
final class AuthViewModel: ObservableObject {

    @Published var isAuthenticated: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    private let authManager = GoogleAuthManager.shared

    init() {
        isAuthenticated = authManager.isAuthenticated
    }

    func signIn(presentationAnchor: ASPresentationAnchor) async {
        isLoading = true
        errorMessage = nil

        await authManager.signIn(presentationAnchor: presentationAnchor)

        isLoading = false
        isAuthenticated = authManager.isAuthenticated
        errorMessage = authManager.error?.localizedDescription
    }

    func signOut() async {
        await authManager.signOut()
        isAuthenticated = false
    }
}
