import AuthenticationServices
import SwiftUI

struct AuthView: View {

    @StateObject private var viewModel = AuthViewModel()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            backgroundGradient

            VStack(spacing: 40) {
                Spacer()

                // MARK: Hero
                VStack(spacing: 16) {
                    Image(systemName: "creditcard.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 80, height: 80)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.2), radius: 10)

                    Text("ExpenseTracker")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.white)

                    Text("Your expenses. On your phone.\nZero cloud. Zero tracking.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                }

                Spacer()

                // MARK: Privacy Highlights
                VStack(spacing: 12) {
                    privacyBadge(icon: "lock.shield.fill",  text: "Read-only Gmail access")
                    privacyBadge(icon: "iphone",            text: "100% on-device processing")
                    privacyBadge(icon: "eye.slash.fill",    text: "No analytics · No cloud storage")
                }
                .padding(.horizontal, 32)

                Spacer()

                // MARK: Sign In Button
                VStack(spacing: 14) {
                    SignInWithGoogleButton {
                        Task { await signIn() }
                    }
                    .frame(height: 52)
                    .padding(.horizontal, 32)
                    .disabled(viewModel.isLoading)

                    if viewModel.isLoading {
                        ProgressView()
                            .tint(.white)
                    }

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }

                // MARK: Privacy Footer
                Text("Emails are read in-memory only. Raw content is never stored or transmitted.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.bottom, 32)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Sign In

    private func signIn() async {
        guard let anchor = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow }) else { return }

        await viewModel.signIn(presentationAnchor: anchor)
    }

    // MARK: - Sub-Views

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [Color(hex: "1a1a2e"), Color(hex: "16213e"), Color(hex: "0f3460")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func privacyBadge(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color(hex: "e94560"))
                .frame(width: 24)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Google Sign-In Button (custom, no external SDK)

struct SignInWithGoogleButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                // Google "G" logo approximation using SF Symbols
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 32, height: 32)
                    Text("G")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color(hex: "4285F4"))
                }
                Text("Sign in with Google")
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Color(hex: "4285F4"), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Color Extension

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
