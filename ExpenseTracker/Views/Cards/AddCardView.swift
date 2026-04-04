import SwiftUI

struct AddCardView: View {

    @ObservedObject var viewModel: CardViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var cardName = ""
    @State private var last4Digits = ""
    @State private var senderEmail = ""
    @State private var additionalSenderEmails: [String] = []
    @State private var newAdditionalEmail = ""
    @State private var billingDate = 1
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Card Info") {
                    TextField("Card Name (e.g. Live+)", text: $cardName)
                        .textInputAutocapitalization(.words)

                    TextField("Last 4 Digits", text: $last4Digits)
                        .keyboardType(.numberPad)
                        .onChange(of: last4Digits) {
                            // Clamp to 4 characters
                            if last4Digits.count > 4 {
                                last4Digits = String(last4Digits.prefix(4))
                            }
                        }
                }

                Section("Primary Sender Email") {
                    TextField("e.g. alerts@icicibank.com", text: $senderEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if !existingSenders.isEmpty {
                        DisclosureGroup("Use existing sender") {
                            ForEach(existingSenders, id: \.self) { sender in
                                Button(sender) {
                                    senderEmail = sender
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }

                Section {
                    ForEach(additionalSenderEmails, id: \.self) { email in
                        Text(email)
                            .font(.subheadline)
                    }
                    .onDelete { additionalSenderEmails.remove(atOffsets: $0) }

                    HStack {
                        TextField("Add another sender…", text: $newAdditionalEmail)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            let cleaned = newAdditionalEmail
                                .trimmingCharacters(in: .whitespaces).lowercased()
                            guard !cleaned.isEmpty,
                                  !additionalSenderEmails.contains(cleaned),
                                  cleaned != senderEmail.trimmingCharacters(in: .whitespaces).lowercased()
                            else { return }
                            additionalSenderEmails.append(cleaned)
                            newAdditionalEmail = ""
                        } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                        .disabled(newAdditionalEmail.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Additional Senders (optional)")
                } footer: {
                    Text("Add alternate sender addresses from the same bank, e.g. auto-pay notifications.")
                }

                Section("Billing Cycle") {
                    Picker("Billing Date", selection: $billingDate) {
                        ForEach(1...31, id: \.self) { day in
                            Text("\(day)").tag(day)
                        }
                    }

                    Text("Monthly spend resets on this date.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("Add Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveCard()
                    }
                    .disabled(isSaving)
                }
            }
            .overlay {
                if isSaving {
                    ProgressView("Saving & syncing…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var existingSenders: [String] {
        SenderAddressStore.shared.senders
    }

    private func saveCard() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await viewModel.addCard(
                    cardName: cardName,
                    last4Digits: last4Digits,
                    senderEmail: senderEmail,
                    additionalSenderEmails: additionalSenderEmails,
                    billingDate: billingDate
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
