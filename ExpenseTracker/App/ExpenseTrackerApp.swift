import SwiftUI

@main
struct ExpenseTrackerApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var authManager = GoogleAuthManager.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if authManager.isAuthenticated {
                    MainTabView()
                } else {
                    AuthView()
                }
            }
            .animation(.easeInOut, value: authManager.isAuthenticated)
        }
    }
}

// MARK: - Main Tab View

struct MainTabView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem {
                    Label("Dashboard", systemImage: "chart.pie.fill")
                }

            NavigationStack {
                TransactionListView()
            }
                .tabItem {
                    Label("Transactions", systemImage: "list.bullet.rectangle")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
        }
    }
}

// MARK: - Settings View (minimal)

struct SettingsView: View {

    @StateObject private var authManager = GoogleAuthManager.shared
    @State private var showSignOutConfirm = false
    @State private var showResetConfirm   = false

    var body: some View {
        NavigationStack {
            List {
                Section("Account") {
                    if let email = authManager.userEmail {
                        Label(email, systemImage: "person.circle")
                    }
                    Button("Sign Out", role: .destructive) {
                        showSignOutConfirm = true
                    }
                }

                Section("Sync") {
                    NavigationLink {
                        CardListView()
                    } label: {
                        Label("Credit Cards", systemImage: "creditcard.fill")
                    }
                    NavigationLink {
                        SenderListView()
                    } label: {
                        Label("Transaction Senders", systemImage: "envelope.fill")
                    }
                    Button("Sync Now") {
                        Task { try? await BackgroundSyncManager.shared.syncNow() }
                    }
                }

                Section("Privacy") {
                    Label("All data stored locally on this device", systemImage: "lock.iphone")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    Label("Gmail access: read-only", systemImage: "envelope.badge.shield.half.filled")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    Label("No analytics or tracking", systemImage: "eye.slash")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                }

                Section("Data") {
                    Button("Reset All Data", role: .destructive) {
                        showResetConfirm = true
                    }
                }

                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 4) {
                            Text("ExpenseTracker")
                                .font(.caption.weight(.semibold))
                            Text("Privacy-first · On-device · Open")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Sign Out?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { Task { await authManager.signOut() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will remove stored tokens. Your transaction history stays on device.")
            }
            .confirmationDialog("Reset All Data?", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Reset Everything", role: .destructive) {
                    Task { await resetAllData() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes all transactions, cards, and sync history from this device. Gmail data is not affected.")
            }
        }
    }

    // MARK: - Reset

    private func resetAllData() async {
        // Order matters: clear transactions first, then cards, then the processed-message
        // tracker (which gates re-ingestion). SenderAddressStore is cleared last.
        try? await TransactionRepository.shared.deleteAll()
        try? await CreditCardRepository.shared.deleteAll()
        try? await ProcessedMessageTracker.shared.deleteAll()
        await MainActor.run {
            // Wipe every configured sender so the next sync starts completely fresh
            SenderAddressStore.shared.senders.forEach {
                SenderAddressStore.shared.remove($0)
            }
        }
    }
}
