import SwiftUI
import UIKit

struct ScanView: View {
    @State private var obverseImage: UIImage?
    @State private var reverseImage: UIImage?
    @State private var activePicker: ActiveImagePicker?
    @State private var isIdentifying = false
    @State private var result: IdentificationResult?
    @State private var errorMessage: String?

    private let identifier = GeminiStampIdentifier()

    private var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    scanHero

                    SelectedImageView(title: "Obverse", image: obverseImage)
                    imageActions(for: .obverse)

                    SelectedImageView(title: "Reverse Optional", image: reverseImage)
                    imageActions(for: .reverse)

                    Button {
                        Task { await identify() }
                    } label: {
                        HStack {
                            if isIdentifying {
                                ProgressView()
                            }
                            Text(isIdentifying ? "Identifying..." : "Identify Stamp")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.stampTeal)
                    .disabled(obverseImage == nil || isIdentifying)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Identification")
            .sheet(item: $activePicker) { picker in
                ImagePicker(
                    source: picker.source,
                    image: picker.target == .obverse ? $obverseImage : $reverseImage
                )
            }
            .sheet(item: $result) { result in
                IdentificationResultView(
                    result: result,
                    obverseImage: obverseImage,
                    reverseImage: reverseImage
                )
            }
            .alert("Identification Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var scanHero: some View {
        ZStack {
            Image("scan-stamp2")
                .resizable()
                .scaledToFill()
                .frame(height: 240)
                .clipped()
                .overlay(.black.opacity(0.25))

            VStack(spacing: 12) {
                Image(systemName: "viewfinder")
                    .font(.system(size: 52, weight: .medium))
                Text("Scan the stamp front first")
                    .font(.title2.bold())
                Text("Add the reverse when gum, hinge marks, or faults matter.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            .padding(22)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func imageActions(for target: PickerTarget) -> some View {
        HStack(spacing: 12) {
            Button {
                activePicker = ActiveImagePicker(target: target, source: .camera)
            } label: {
                Label("Camera", systemImage: "camera")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!isCameraAvailable)

            Button {
                activePicker = ActiveImagePicker(target: target, source: .photoLibrary)
            } label: {
                Label("Photos", systemImage: "photo.on.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private func identify() async {
        isIdentifying = true
        defer { isIdentifying = false }

        do {
            result = try await identifier.identify(obverse: obverseImage, reverse: reverseImage)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ActiveImagePicker: Identifiable {
    let target: PickerTarget
    let source: ImagePicker.Source

    var id: String { "\(target.rawValue)-\(source.id)" }
}

private enum PickerTarget: String {
    case obverse
    case reverse
}

extension ImagePicker.Source {
    var id: String {
        switch self {
        case .camera:
            return "camera"
        case .photoLibrary:
            return "photoLibrary"
        }
    }
}

extension IdentificationResult: Identifiable {
    var id: String { rawResponse + identification.displayTitle }
}

