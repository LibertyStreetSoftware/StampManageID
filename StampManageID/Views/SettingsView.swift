import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var onSubscribe: (() -> Void)? = nil
    @AppStorage(StampIdentificationMode.storageKey) private var identificationMode = StampIdentificationMode.defaultMode
    @AppStorage(IdentifyStart.storageKey) private var identifyStart = IdentifyStart.camera
    @AppStorage(IdentifyStart.automaticKey) private var automaticID = true
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = true
    @State private var isShowingAbout = false
    @State private var isShowingResetConfirmation = false
    @State private var resetErrorMessage: String?

    private var accent: Color {
        colorScheme == .dark
            ? Color(red: 0.34, green: 0.83, blue: 0.76)
            : Color(red: 0, green: 0.45, blue: 0.39)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.title.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if #available(iOS 26.0, *) {
                    doneButton.buttonStyle(.glass)
                } else {
                    doneButton.buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 15)

            ScrollView {
                VStack(alignment: .leading, spacing: 25) {
                    group("Identification Mode") {
                        modeRow(.fast, title: "Fast", detail: "Everyday stamps and bulk scans")
                        divider
                        modeRow(.medium, title: "Medium", detail: "More detail for each stamp")
                        divider
                        modeRow(.high, title: "High", detail: "Difficult or unusual stamps")
                    }

                    group("Scanning") {
                        ViewThatFits(in: .horizontal) {
                            LabeledContent("When I Tap Identify") {
                                identifyStartPicker.fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("When I Tap Identify")
                                identifyStartPicker
                            }
                        }
                        .settingsRow()
                        divider
                        Toggle(isOn: $automaticID) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Automatically Identify After Capture")
                                Text("Send single stamps from Camera or Photos for identification without reviewing first.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .tint(.stampTeal)
                        .settingsRow(verticalPadding: 13)
                        divider
                        Toggle("Save Scans to Photos", isOn: $saveCameraCapturesToPhotoLibrary)
                            .tint(.stampTeal)
                            .settingsRow()
                    }

                    subscriptionSection
                    appSection
                    databaseSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 25)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(isPresented: $isShowingAbout) {
            AboutView()
        }
        .confirmationDialog(
            "Reset database?",
            isPresented: $isShowingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete All Saved Stamps", role: .destructive) {
                resetDatabase()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete all records in the stamps table. The collection UI will be empty afterward.")
        }
        .alert("Reset Failed", isPresented: Binding(
            get: { resetErrorMessage != nil },
            set: { if !$0 { resetErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resetErrorMessage ?? "")
        }
    }

    private var identifyStartPicker: some View {
        Picker("When I Tap Identify", selection: $identifyStart) {
            Text("Open Camera").tag(IdentifyStart.camera)
            Text("Open Photos").tag(IdentifyStart.photos)
            Text("Ask Each Time").tag(IdentifyStart.ask)
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private var doneButton: some View {
        Button { dismiss() } label: {
            ViewThatFits(in: .horizontal) {
                Text("Done").fixedSize()
                Image(systemName: "checkmark").accessibilityLabel("Done")
            }
        }
        .font(.body.weight(.semibold))
        .controlSize(.large)
    }

    private func group<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.7))
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 14)
            VStack(alignment: .leading, spacing: 0, content: content)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 21))
        }
    }

    private var divider: some View {
        Divider().padding(.leading, 16)
    }

    private func modeRow(_ mode: StampIdentificationMode, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        let selected = identificationMode == mode
        let titleLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 8))
        return Button {
            identificationMode = mode
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    titleLayout {
                        Text(title).font(.body.weight(.semibold))
                        if mode == .defaultMode {
                            Text("Default").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        }
                    }
                    Text(detail).font(.subheadline).foregroundStyle(.primary.opacity(0.7))
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .font(.body.bold())
                    .foregroundStyle(accent)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .settingsRow(verticalPadding: 13)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var subscriptionSection: some View {
        group("Subscription") {
            LabeledContent("Status") {
                Text(appState.subscriptionState.displayValue)
                    .foregroundStyle(appState.subscriptionState == .active ? accent : Color.secondary)
            }
            .settingsRow()

            if let message = appState.subscriptionState.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }

            divider
            Button {
                Task { await appState.refreshSubscriptionStatus(forceRefresh: true) }
            } label: {
                Label("Refresh Subscription Status", systemImage: "arrow.clockwise").settingsRow()
            }
            .buttonStyle(.plain)
            .disabled(appState.subscriptionState == .checking)

            if !appState.hasActiveSubscription, appState.subscriptionState != .checking, let onSubscribe {
                divider
                Button {
                    dismiss()
                    onSubscribe()
                } label: {
                    Text("Subscribe").font(.headline).settingsRow()
                }
                .disabled(appState.subscriptionState == .notConfigured)
            }
        }
    }

    private var appSection: some View {
        group("App") {
            Button {
                isShowingAbout = true
            } label: {
                HStack {
                    Text("About StampManage ID")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .settingsRow()
            }
            .buttonStyle(.plain)
            divider
            Button {
                hasCompletedOnboarding = false
            } label: {
                Label("Repeat Onboarding", systemImage: "rectangle.on.rectangle.angled").settingsRow()
            }
            if let websiteURL {
                divider
                Link(destination: websiteURL) {
                    Label("StampManage Identifier Website", systemImage: "safari").settingsRow()
                }
            }
        }
    }

    private var databaseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            group("Database") {
                LabeledContent("Status", value: appState.databaseStatus).settingsRow()
                divider
                LabeledContent("Saved records", value: "\(appState.savedStamps.count)").settingsRow()
                divider
                Button(role: .destructive) {
                    isShowingResetConfirmation = true
                } label: {
                    Label("Reset Database", systemImage: "trash").settingsRow()
                }
                .disabled(appState.savedStamps.isEmpty)
            }
            Text("Deletes all saved stamp records from the local stamps table.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
        }
    }

    private var websiteURL: URL? {
        URL(string: "https://stampmanageidentifier.app")
    }

    private func resetDatabase() {
        do {
            try appState.resetDatabase()
        } catch {
            resetErrorMessage = error.localizedDescription
        }
    }
}

private extension View {
    func settingsRow(verticalPadding: CGFloat = 10) -> some View {
        padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
            .multilineTextAlignment(.leading)
    }
}
