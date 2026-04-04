import SwiftUI

struct CardDetailView: View {

    let card: CreditCard
    @ObservedObject var viewModel: CardViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var transactions: [Transaction] = []
    @State private var showDeleteConfirmation = false
    @State private var showManageSenders = false

    var body: some View {
        List {
            // MARK: Card Info
            Section("Card") {
                LabeledContent("Card Name", value: card.cardName)
                LabeledContent("Last 4 Digits", value: card.last4Digits)
                LabeledContent("Billing Date", value: "\(card.billingDate) of each month")
            }

            // MARK: Sender Emails
            Section {
                LabeledContent("Primary", value: card.senderEmail)
                ForEach(card.additionalSenderEmails, id: \.self) { email in
                    LabeledContent("Additional", value: email)
                }
                Button {
                    showManageSenders = true
                } label: {
                    Label("Manage Senders", systemImage: "envelope.badge.plus")
                }
            } header: {
                Text("Sender Emails")
            } footer: {
                if card.additionalSenderEmails.isEmpty {
                    Text("Add alternate addresses (e.g. auto-pay) to route them to this card.")
                }
            }

            // MARK: Billing Cycle
            Section("Current Billing Cycle") {
                let cycleStart = viewModel.currentCycleStart(for: card)
                let cycleEnd = viewModel.currentCycleEnd(for: card)
                LabeledContent("From", value: formatDate(cycleStart))
                LabeledContent("To", value: formatDate(cycleEnd))

                let spend = viewModel.cardSpends[card.id] ?? .zero
                LabeledContent("Cycle Spend") {
                    Text(formatDecimal(spend))
                        .font(.headline)
                        .foregroundStyle(spend > 0 ? .red : .secondary)
                }
            }

            // MARK: Sync
            Section("Sync") {
                if let lastSynced = card.lastSyncedDate {
                    LabeledContent("Last Synced", value: formatDateTime(lastSynced))
                } else {
                    LabeledContent("Last Synced", value: "Never")
                }

                Button {
                    Task { await viewModel.syncCard(card) }
                } label: {
                    if viewModel.isSyncing {
                        ProgressView()
                    } else {
                        Label("Sync Now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(viewModel.isSyncing)
            }

            // MARK: Transactions
            Section("Transactions This Cycle") {
                if transactions.isEmpty {
                    Text("No transactions in this billing cycle.")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                } else {
                    ForEach(transactions) { tx in
                        NavigationLink {
                            TransactionDetailView(transaction: tx)
                        } label: {
                            TransactionRowView(transaction: tx)
                        }
                    }
                }
            }

            // MARK: Delete
            Section {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    HStack {
                        Spacer()
                        Label("Delete Card", systemImage: "trash")
                        Spacer()
                    }
                }
            }
        }
        .navigationTitle(card.cardName)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Delete Card?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    await viewModel.deleteCard(card)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will remove \"\(card.cardName)\" and unlink its transactions. This cannot be undone.")
        }
        .sheet(isPresented: $showManageSenders) {
            ManageSendersView(card: card, viewModel: viewModel)
        }
        .task {
            await viewModel.loadCardSpends()
            let loaded = await viewModel.currentCycleTransactions(for: card)
            transactions = loaded.map { tx in
                Transaction(id: tx.id, gmailMessageID: tx.gmailMessageID, amount: tx.amount, currency: tx.currency, merchant: tx.merchant, date: tx.date, type: tx.type, category: tx.category, maskedCard: tx.maskedCard, bank: card.cardName, notes: tx.notes, cardID: tx.cardID, senderEmail: tx.senderEmail, createdAt: tx.createdAt)
            }
        }
    }

    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: date)
    }

    private func formatDateTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: date)
    }

    private func formatDecimal(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        return formatter.string(from: value as NSDecimalNumber) ?? "$0.00"
    }
}

// MARK: - Manage Senders Sheet

private struct ManageSendersView: View {

    let card: CreditCard
    @ObservedObject var viewModel: CardViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var additionalEmails: [String]
    @State private var newEmail = ""
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(card: CreditCard, viewModel: CardViewModel) {
        self.card = card
        self.viewModel = viewModel
        _additionalEmails = State(initialValue: card.additionalSenderEmails)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Primary Sender") {
                    Text(card.senderEmail)
                        .foregroundStyle(.secondary)
                }

                Section {
                    ForEach(additionalEmails, id: \.self) { email in
                        Text(email)
                    }
                    .onDelete { additionalEmails.remove(atOffsets: $0) }

                    HStack {
                        TextField("Add sender email…", text: $newEmail)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            let cleaned = newEmail.trimmingCharacters(in: .whitespaces).lowercased()
                            guard !cleaned.isEmpty,
                                  cleaned != card.senderEmail,
                                  !additionalEmails.contains(cleaned)
                            else { return }
                            additionalEmails.append(cleaned)
                            newEmail = ""
                        } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                        .disabled(newEmail.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Additional Senders")
                } footer: {
                    Text("Emails from any listed sender that mention card \(card.last4Digits) will be linked to this card.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("Sender Emails")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving)
                }
            }
            .overlay {
                if isSaving {
                    ProgressView("Saving…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await viewModel.updateAdditionalSenders(for: card, emails: additionalEmails)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
