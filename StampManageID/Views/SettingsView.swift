import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("defaultScanReverse") private var defaultScanReverse = false
    @AppStorage("identificationModel") private var identificationModel = "gemini-3.1-pro-preview"
    @State private var apiKey = KeychainStore.read("gemini_api_key")
    @State private var savedKeyMessage = ""
    @State private var isAPIKeyStored = !KeychainStore.read("gemini_api_key").isEmpty

    var body: some View {
        NavigationStack {
            Form {
                Section("Gemini") {
                    SecureField("API Key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Identification model", text: $identificationModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    LabeledContent("API key", value: isAPIKeyStored ? "Stored" : "Missing")

                    Button("Save API Key") {
                        saveAPIKey()
                    }

                    if !savedKeyMessage.isEmpty {
                        Text(savedKeyMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Scanning") {
                    Toggle("Ask for reverse image by default", isOn: $defaultScanReverse)
                }

                Section("Database") {
                    LabeledContent("Status", value: appState.databaseStatus)
                    LabeledContent("Saved records", value: "\(appState.savedStamps.count)")
                    LabeledContent("File", value: appState.database.databaseURL.lastPathComponent)
                }

                Section("About") {
                    LabeledContent("App", value: "StampManage ID")
                    LabeledContent("Version", value: "1.0")
                    Text("Uses the bundled prompt1.txt file and local stampdata.db database.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                apiKey = KeychainStore.read("gemini_api_key")
                isAPIKeyStored = !apiKey.isEmpty
            }
        }
    }

    private func saveAPIKey() {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = trimmedKey

        guard KeychainStore.save(trimmedKey, for: "gemini_api_key") else {
            isAPIKeyStored = false
            savedKeyMessage = "API key could not be saved."
            return
        }

        let storedKey = KeychainStore.read("gemini_api_key")
        isAPIKeyStored = !storedKey.isEmpty
        savedKeyMessage = isAPIKeyStored ? "API key saved." : "API key removed."
    }
}
