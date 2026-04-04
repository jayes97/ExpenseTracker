import SwiftUI

struct SenderListView: View {

    @StateObject private var store = SenderAddressStore.shared
    @State private var showAddAlert = false
    @State private var newEmail = ""
    @State private var errorMessage: String?

    var body: some View {
        List {
            if store.senders.isEmpty {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "envelope.badge.person.crop")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No senders configured")
                            .font(.headline)
                        Text("Add your bank's transaction alert email addresses to start tracking expenses.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                Section("Configured Senders") {
                    ForEach(store.senders, id: \.self) { email in
                        Label(email, systemImage: "envelope.fill")
                            .font(.subheadline)
                    }
                    .onDelete { offsets in
                        store.remove(at: offsets)
                    }
                }
            }

            Section {
                Button {
                    newEmail = ""
                    errorMessage = nil
                    showAddAlert = true
                } label: {
                    Label("Add Sender Email", systemImage: "plus.circle.fill")
                }
            }

            Section {
                Text("Only emails from these addresses will be fetched from Gmail. Add the exact email address that your bank uses to send transaction alerts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Transaction Senders")
        .toolbar {
            if !store.senders.isEmpty {
                EditButton()
            }
        }
        .alert("Add Sender Email", isPresented: $showAddAlert) {
            TextField("e.g. alerts@icicibank.com", text: $newEmail)
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
                .autocorrectionDisabled()
            Button("Add") { addSender() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let errorMessage {
                Text(errorMessage)
            } else {
                Text("Enter the email address your bank uses to send transaction alerts.")
            }
        }
    }

    private func addSender() {
        let cleanedEmail = newEmail.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            try store.add(cleanedEmail)
            withAnimation {
                // Dismiss and reset so the list refreshes immediately.
                showAddAlert = false
                errorMessage = nil
                newEmail = ""
            }
        } catch {
            errorMessage = error.localizedDescription
            // Re-show alert with error
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                showAddAlert = true
            }
        }
    }
}
