import SwiftUI

struct TransactionDetailView: View {

    let transaction: Transaction
    @State private var selectedCategory: TransactionCategory
    @State private var showDeleteConfirmation = false
    @Environment(\.dismiss) private var dismiss
    private let repository = TransactionRepository.shared

    init(transaction: Transaction) {
        self.transaction = transaction
        self._selectedCategory = State(initialValue: transaction.category)
    }

    var body: some View {
        List {
            // MARK: Header Section
            Section {
                VStack(spacing: 8) {
                    Text(selectedCategory.emoji)
                        .font(.system(size: 52))

                    Text(transaction.formattedAmount)
                        .font(.system(size: 36, weight: .bold, design: .rounded))

                    Text(transaction.merchant)
                        .font(.headline)
                        .multilineTextAlignment(.center)

                    Label(transaction.type.rawValue, systemImage: typeIcon)
                        .font(.subheadline)
                        .foregroundStyle(typeColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(typeColor.opacity(0.12), in: Capsule())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            // MARK: Details
            Section("Transaction Details") {
                detailRow(label: "Date",     value: transaction.formattedDate,    icon: "calendar")
                detailRow(label: "Bank",     value: transaction.bank,             icon: "building.columns")

                HStack {
                    Label("Category", systemImage: "tag")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    Spacer()
                    Picker("", selection: $selectedCategory) {
                        ForEach(TransactionCategory.allCases, id: \.self) { category in
                            Text("\(category.emoji) \(category.rawValue)")
                                .tag(category)
                        }
                    }
                    .labelsHidden()
                }
                .onChange(of: selectedCategory) {
                    Task {
                        try? await repository.updateCategory(
                            transactionID: transaction.id,
                            newCategory: selectedCategory
                        )
                    }
                }

                if let card = transaction.maskedCard {
                    detailRow(label: "Card", value: card, icon: "creditcard")
                }

                detailRow(label: "Currency", value: transaction.currency, icon: "dollarsign.circle")
            }

            // MARK: Note
            if let notes = transaction.notes {
                Section("Email Context") {
                    Text(notes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            // MARK: Privacy Notice
            Section {
                Label(
                    "Raw email content was never stored. Only structured fields are saved.",
                    systemImage: "lock.shield"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(transaction.merchant)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .destructiveAction) {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                }
            }
        }
        .confirmationDialog(
            "Delete Transaction?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task {
                    try? await repository.delete(transactionID: transaction.id)
                    NotificationCenter.default.post(name: .transactionDeleted, object: nil)
                    dismiss()
                }
            }
        } message: {
            Text("This transaction will be permanently removed and won't be imported again on future syncs.")
        }
    }

    private func detailRow(label: String, value: String, icon: String) -> some View {
        HStack {
            Label(label, systemImage: icon)
                .foregroundStyle(.secondary)
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
        }
    }

    private var typeIcon: String {
        switch transaction.type {
        case .debit:   return "arrow.up.circle"
        case .credit:  return "arrow.down.circle"
        case .refund:  return "arrow.counterclockwise.circle"
        case .payment: return "checkmark.circle"
        case .unknown: return "questionmark.circle"
        }
    }

    private var typeColor: Color {
        switch transaction.type {
        case .credit, .refund: return .green
        case .debit, .payment: return .red
        case .unknown:         return .gray
        }
    }
}
