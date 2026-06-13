import AVFoundation
import Photos
import SwiftUI
import UIKit

struct ImagePicker: UIViewControllerRepresentable {
    enum Source {
        case camera
        case photoLibrary

        var uiSourceType: UIImagePickerController.SourceType {
            switch self {
            case .camera:
                return .camera
            case .photoLibrary:
                return .photoLibrary
            }
        }
    }

    let source: Source
    @Binding var image: UIImage?
    let saveCameraCapturesToPhotoLibrary: Bool
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIViewController {
        if source == .camera, UIImagePickerController.isSourceTypeAvailable(.camera) {
            return StampCameraViewController(
                saveCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                onImage: { pickedImage in
                    image = pickedImage.normalizedForStampCapture()
                    dismiss()
                },
                onCancel: {
                    dismiss()
                }
            )
        }

        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: ImagePicker

        init(parent: ImagePicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let original = info[.originalImage] as? UIImage {
                parent.image = original.normalizedForStampCapture()
            } else if let edited = info[.editedImage] as? UIImage {
                parent.image = edited.normalizedForStampCapture()
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

private final class StampCameraViewController: UIViewController, AVCapturePhotoCaptureDelegate {
    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "StampCameraSessionQueue")
    private let saveCapturesToPhotoLibrary: Bool
    private let onImage: (UIImage) -> Void
    private let onCancel: () -> Void
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var videoDevice: AVCaptureDevice?

    init(saveCapturesToPhotoLibrary: Bool, onImage: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
        self.saveCapturesToPhotoLibrary = saveCapturesToPhotoLibrary
        self.onImage = onImage
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .allButUpsideDown
    }

    override var shouldAutorotate: Bool {
        true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureControls()
        configureTapToFocus()
        requestCameraAccessAndStart()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        updatePreviewOrientation()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [session] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    private func requestCameraAccessAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSessionAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] isGranted in
                guard isGranted else {
                    DispatchQueue.main.async { self?.onCancel() }
                    return
                }
                self?.configureSessionAndStart()
            }
        default:
            onCancel()
        }
    }

    private func configureSessionAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            session.beginConfiguration()
            session.sessionPreset = .photo

            guard let camera = Self.bestBackCameraForStampCapture(),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  session.canAddInput(input),
                  session.canAddOutput(photoOutput) else {
                session.commitConfiguration()
                DispatchQueue.main.async { self.onCancel() }
                return
            }

            session.addInput(input)
            session.addOutput(photoOutput)
            videoDevice = camera
            configureCameraForStampCapture(camera)
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(subjectAreaDidChange),
                name: .AVCaptureDeviceSubjectAreaDidChange,
                object: camera
            )
            session.commitConfiguration()

            DispatchQueue.main.async {
                let layer = AVCaptureVideoPreviewLayer(session: self.session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = self.view.bounds
                self.view.layer.insertSublayer(layer, at: 0)
                self.previewLayer = layer
                self.updatePreviewOrientation()
            }

            session.startRunning()
        }
    }

    private static func bestBackCameraForStampCapture() -> AVCaptureDevice? {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera],
            mediaType: .video,
            position: .back
        )
        return discoverySession.devices.first
    }

    private func configureCameraForStampCapture(_ camera: AVCaptureDevice) {
        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }

            if camera.isFocusModeSupported(.continuousAutoFocus) {
                camera.focusMode = .continuousAutoFocus
            } else if camera.isFocusModeSupported(.autoFocus) {
                camera.focusMode = .autoFocus
            }

            if camera.isAutoFocusRangeRestrictionSupported {
                camera.autoFocusRangeRestriction = .near
            }

            if camera.isSmoothAutoFocusSupported {
                camera.isSmoothAutoFocusEnabled = true
            }

            if camera.isExposureModeSupported(.continuousAutoExposure) {
                camera.exposureMode = .continuousAutoExposure
            }

            if camera.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                camera.whiteBalanceMode = .continuousAutoWhiteBalance
            }

            camera.isSubjectAreaChangeMonitoringEnabled = true
        } catch {
            return
        }
    }

    private func configureTapToFocus() {
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(focusOnTap(_:)))
        view.addGestureRecognizer(tapGesture)
    }

    private func focus(at devicePoint: CGPoint) {
        guard let camera = videoDevice else { return }

        sessionQueue.async {
            do {
                try camera.lockForConfiguration()
                defer { camera.unlockForConfiguration() }

                if camera.isFocusPointOfInterestSupported {
                    camera.focusPointOfInterest = devicePoint
                }
                if camera.isFocusModeSupported(.autoFocus) {
                    camera.focusMode = .autoFocus
                }

                if camera.isExposurePointOfInterestSupported {
                    camera.exposurePointOfInterest = devicePoint
                }
                if camera.isExposureModeSupported(.continuousAutoExposure) {
                    camera.exposureMode = .continuousAutoExposure
                }
            } catch {
                return
            }
        }
    }

    private func configureControls() {
        let shutterButton = UIButton(type: .system)
        shutterButton.translatesAutoresizingMaskIntoConstraints = false
        shutterButton.backgroundColor = .white
        shutterButton.layer.cornerRadius = 38
        shutterButton.layer.borderColor = UIColor.white.withAlphaComponent(0.35).cgColor
        shutterButton.layer.borderWidth = 6
        shutterButton.accessibilityLabel = "Take Photo"
        shutterButton.addTarget(self, action: #selector(capturePhoto), for: .touchUpInside)

        let cancelButton = UIButton(type: .system)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        cancelButton.tintColor = .white
        cancelButton.accessibilityLabel = "Cancel"
        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)

        view.addSubview(shutterButton)
        view.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            shutterButton.widthAnchor.constraint(equalToConstant: 76),
            shutterButton.heightAnchor.constraint(equalToConstant: 76),
            shutterButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),

            cancelButton.widthAnchor.constraint(equalToConstant: 48),
            cancelButton.heightAnchor.constraint(equalToConstant: 48),
            cancelButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            cancelButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16)
        ])
    }

    @objc private func focusOnTap(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: view)
        guard let previewLayer else { return }
        focus(at: previewLayer.captureDevicePointConverted(fromLayerPoint: location))
    }

    @objc private func subjectAreaDidChange() {
        focus(at: CGPoint(x: 0.5, y: 0.5))
    }

    @objc private func capturePhoto() {
        let settings = AVCapturePhotoSettings()
        if let connection = photoOutput.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = currentVideoOrientation
        }
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    @objc private func cancel() {
        onCancel()
    }

    private func updatePreviewOrientation() {
        guard let connection = previewLayer?.connection, connection.isVideoOrientationSupported else { return }
        connection.videoOrientation = currentVideoOrientation
    }

    private var currentVideoOrientation: AVCaptureVideoOrientation {
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft:
            return .landscapeLeft
        case .landscapeRight:
            return .landscapeRight
        case .portraitUpsideDown:
            return .portraitUpsideDown
        default:
            return .portrait
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            return
        }

        if saveCapturesToPhotoLibrary {
            savePhotoToLibrary(data)
        }
        onImage(image)
    }

    private func savePhotoToLibrary(_ data: Data) {
        PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }
    }
}

private extension UIImage {
    func normalizedForStampCapture() -> UIImage {
        guard imageOrientation != .up else { return self }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
