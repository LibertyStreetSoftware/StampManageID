import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("defaultScanReverse") private var defaultScanReverse = false
    @AppStorage("identificationModel") private var identificationModel = "gemini-3.1-pro-preview"
    @State private var apiKey = KeychainStore.read("gemini_api_key")
    @State private var savedKeyMessage = ""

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

                    Button("Save API Key") {
                        KeychainStore.save(apiKey, for: "gemini_api_key")
                        savedKeyMessage = "API key saved."
                    }

                    if !savedKeyMessage.isEmpty {
                        Text(savedKeyMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Scanning") {
                    Toggle("Ask for reverse image by default", isOn: $defaultScanReverse)
                    LabeledContent("Mock mode", value: apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "On" : "Off")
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
        }
    }
}

