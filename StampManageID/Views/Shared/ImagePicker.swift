import AVFoundation
import CoreMotion
import Photos
import SwiftUI
import UIKit

struct ImagePicker: UIViewControllerRepresentable {
    enum Source: Identifiable {
        case camera
        case photoLibrary

        var id: Self { self }

        var uiSourceType: UIImagePickerController.SourceType {
            switch self {
            case .camera:
                return .camera
            case .photoLibrary:
                return .photoLibrary
            }
        }
    }

    enum CaptureMode {
        case identification
        case centering
        case separator
        case perforation
    }

    let source: Source
    @Binding var image: UIImage?
    let saveCameraCapturesToPhotoLibrary: Bool
    var captureMode: CaptureMode = .identification
    var cameraSide: StampPhotoSide?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIViewController {
        if source == .camera, UIImagePickerController.isSourceTypeAvailable(.camera) {
            return StampCameraViewController(
                saveCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                captureMode: captureMode,
                side: cameraSide,
                onImage: { framedPhoto, _ in
                    image = framedPhoto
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
            if let picked = (info[.originalImage] ?? info[.editedImage]) as? UIImage {
                parent.image = picked.normalizedForStampCapture()
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// Identify owns its camera inside the tab. Other tools still present ImagePicker modally.
struct IdentifyCamera: UIViewControllerRepresentable {
    let side: StampPhotoSide
    let saveCapturesToPhotoLibrary: Bool
    let onImage: (_ photo: UIImage, _ allowsMultiple: Bool) -> Void
    let onPhotos: () -> Void
    let onUnavailable: () -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        StampCameraViewController(
            saveCapturesToPhotoLibrary: saveCapturesToPhotoLibrary,
            captureMode: .identification,
            side: side,
            onPhotos: onPhotos,
            onUnavailable: onUnavailable,
            onImage: onImage,
            onCancel: onCancel
        )
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

private final class CameraControlsView: UIView {
    // With controls over the preview, let touches between buttons pass
    // through to the draggable guide and tap-to-focus gesture.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let target = super.hitTest(point, with: event)
        return target === self ? nil : target
    }
}

private final class StampCameraViewController: UIViewController, AVCapturePhotoCaptureDelegate {
    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "StampCameraSessionQueue")
    private let saveCapturesToPhotoLibrary: Bool
    private let captureMode: ImagePicker.CaptureMode
    private let side: StampPhotoSide?
    private let onPhotos: (() -> Void)?
    private let onUnavailable: () -> Void
    private let onImage: (UIImage, Bool) -> Void
    private let onCancel: () -> Void
    private let previewView = UIView()
    private let controlsView = CameraControlsView()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var captureFrames: [Int64: StampCaptureFrame] = [:]
    private var videoDevice: AVCaptureDevice?
    private let framingOverlayView = StampCameraFramingOverlayView()
    private let instructionLabel = UILabel()
    private let titleLabel = UILabel()
    private let frameShapeControl = StampCameraFrameShapeControl()
    private let zoomControlBackground = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let zoomSlider = UISlider()
    private let zoomValueLabel = UILabel()
    private let lightButton = UIButton(type: .system)
    private let lightStatusBackground = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let lightStatusLabel = UILabel()
    private var availableLightModes: [StampCameraLightMode] = [.off]
    private var lightMode: StampCameraLightMode = .off
    private var lightStatusHideWorkItem: DispatchWorkItem?
    private let motionManager = CMMotionManager()
    private let flatnessLevelView = StampCameraFlatnessLevelView()
    private let levelFeedbackGenerator = UIImpactFeedbackGenerator(style: .light)
    private var wasCameraLevel = false
    private var isCapturing = false
    private var hasLeftCamera = false

    private var showsFlatnessLevel: Bool {
        true
    }

    init(
        saveCapturesToPhotoLibrary: Bool,
        captureMode: ImagePicker.CaptureMode,
        side: StampPhotoSide? = nil,
        onPhotos: (() -> Void)? = nil,
        onUnavailable: (() -> Void)? = nil,
        onImage: @escaping (UIImage, Bool) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.saveCapturesToPhotoLibrary = saveCapturesToPhotoLibrary
        self.captureMode = captureMode
        self.side = side
        self.onPhotos = onPhotos
        self.onUnavailable = onUnavailable ?? onCancel
        self.onImage = onImage
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        motionManager.stopDeviceMotionUpdates()
        lightStatusHideWorkItem?.cancel()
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
        view.addSubview(previewView)
        view.addSubview(controlsView)
        configureControls()
        configureTapToFocus()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppWillResignActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        requestCameraAccessAndStart()
        startFlatnessMonitorIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        var panels: StampPhotoPanels?
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), let fold = view.reservedRegions(kind: .division).first {
            panels = StampPhotoPanels(bounds: view.bounds, division: fold.frame)
        }
        #endif
        previewView.frame = panels?.photo ?? view.bounds
        controlsView.frame = panels?.controls ?? view.bounds
        framingOverlayView.controlsAreSeparate = panels != nil
        if side != nil, panels == nil {
            // The tab bar and the instruction's translated height both affect the
            // usable frame. Keep the corners out from under the hint and zoom bar.
            controlsView.layoutIfNeeded()
            let top = instructionLabel.frame.maxY + 10
            let bottom = zoomControlBackground.frame.minY - 10
            framingOverlayView.captureArea = bottom - top >= 100 ? top...bottom : nil
        } else {
            framingOverlayView.captureArea = nil
        }
        previewLayer?.frame = previewView.bounds
        updatePreviewOrientation()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hasLeftCamera = true
        motionManager.stopDeviceMotionUpdates()
        lightStatusHideWorkItem?.cancel()
        if lightMode == .torch {
            lightMode = .off
            updateLightButtonAppearance()
        }
        sessionQueue.async { [weak self, session] in
            if let camera = self?.videoDevice {
                Self.setTorch(enabled: false, on: camera)
            }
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
                DispatchQueue.main.async {
                    guard let self, !self.hasLeftCamera else { return }
                    if isGranted {
                        self.configureSessionAndStart()
                    } else {
                        self.onCancel()
                    }
                }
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
                DispatchQueue.main.async {
                    if !self.hasLeftCamera { self.onUnavailable() }
                }
                return
            }

            session.addInput(input)
            session.addOutput(photoOutput)
            videoDevice = camera
            configureCameraForStampCapture(camera)
            configureZoom(for: camera)
            configureLight(for: camera)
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
                layer.frame = self.previewView.bounds
                self.previewView.layer.insertSublayer(layer, at: 0)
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
        previewView.addGestureRecognizer(tapGesture)
    }

    private func configureZoom(for camera: AVCaptureDevice) {
        let minimumZoom = max(camera.minAvailableVideoZoomFactor, 1)
        let maximumZoom = min(camera.maxAvailableVideoZoomFactor, 5)
        let initialZoom = min(max(camera.videoZoomFactor, minimumZoom), maximumZoom)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            zoomSlider.minimumValue = Float(minimumZoom)
            zoomSlider.maximumValue = Float(maximumZoom)
            zoomSlider.value = Float(initialZoom)
            zoomSlider.isEnabled = maximumZoom > minimumZoom
            zoomSlider.alpha = zoomSlider.isEnabled ? 1 : 0.45
            updateZoomAccessibilityValue(initialZoom)
        }
    }

    private func configureLight(for camera: AVCaptureDevice) {
        var modes: [StampCameraLightMode] = [.off]
        if camera.hasTorch, camera.isTorchModeSupported(.on) {
            modes.append(.torch)
        }
        if camera.hasFlash, photoOutput.supportedFlashModes.contains(.on) {
            modes.append(.flash)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            availableLightModes = modes
            lightMode = .off
            lightButton.isHidden = modes.count <= 1
            updateLightButtonAppearance()
        }
    }

    @discardableResult
    private static func setTorch(enabled: Bool, on camera: AVCaptureDevice) -> Bool {
        guard camera.hasTorch else { return !enabled }
        let targetMode: AVCaptureDevice.TorchMode = enabled ? .on : .off
        guard camera.isTorchModeSupported(targetMode) else { return !enabled }
        if enabled && !camera.isTorchAvailable {
            return false
        }

        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            camera.torchMode = targetMode
            return true
        } catch {
            return false
        }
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
        let usesFullPhoto = captureMode != .identification
        let controlsBackgroundView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        controlsBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        controlsBackgroundView.layer.cornerRadius = 22
        controlsBackgroundView.clipsToBounds = true

        let shutterButton = UIButton(type: .system)
        shutterButton.translatesAutoresizingMaskIntoConstraints = false
        shutterButton.backgroundColor = UIColor(white: 0.16, alpha: 1)
        shutterButton.layer.cornerRadius = 44
        shutterButton.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
        shutterButton.layer.borderWidth = 1.5
        shutterButton.accessibilityLabel = String(localized: "Take Photo")
        shutterButton.addTarget(self, action: #selector(capturePhoto), for: .touchUpInside)

        let shutterInnerCircle = UIView()
        shutterInnerCircle.translatesAutoresizingMaskIntoConstraints = false
        shutterInnerCircle.backgroundColor = .white
        shutterInnerCircle.layer.cornerRadius = 35
        shutterInnerCircle.isUserInteractionEnabled = false
        shutterButton.addSubview(shutterInnerCircle)

        NSLayoutConstraint.activate([
            shutterInnerCircle.widthAnchor.constraint(equalToConstant: 70),
            shutterInnerCircle.heightAnchor.constraint(equalToConstant: 70),
            shutterInnerCircle.centerXAnchor.constraint(equalTo: shutterButton.centerXAnchor),
            shutterInnerCircle.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor)
        ])

        let cancelButton = UIButton(type: .system)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        cancelButton.tintColor = .white
        cancelButton.accessibilityLabel = String(localized: "Cancel")
        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        switch captureMode {
        case .identification:
            switch side {
            case .front: titleLabel.text = String(localized: "Identify Stamps")
            case .back: titleLabel.text = String(localized: "Photograph the Back")
            case nil: titleLabel.text = String(localized: "Identify a stamp")
            }
        case .centering: titleLabel.text = String(localized: "Measure Centering")
        case .separator: titleLabel.text = String(localized: "Stamp Separator")
        case .perforation: titleLabel.text = String(localized: "Perforation Gauge")
        }
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8

        lightButton.translatesAutoresizingMaskIntoConstraints = false
        lightButton.layer.cornerRadius = 22
        lightButton.clipsToBounds = true
        lightButton.isHidden = true
        lightButton.accessibilityLabel = String(localized: "Camera light")
        lightButton.addTarget(self, action: #selector(toggleLightMode), for: .touchUpInside)
        updateLightButtonAppearance()

        lightStatusBackground.translatesAutoresizingMaskIntoConstraints = false
        lightStatusBackground.layer.cornerRadius = 15
        lightStatusBackground.clipsToBounds = true
        lightStatusBackground.alpha = 0
        lightStatusBackground.isUserInteractionEnabled = false

        lightStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        lightStatusLabel.textColor = .white
        lightStatusLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        lightStatusLabel.textAlignment = .center
        lightStatusLabel.isAccessibilityElement = false
        lightStatusBackground.contentView.addSubview(lightStatusLabel)

        instructionLabel.translatesAutoresizingMaskIntoConstraints = false
        instructionLabel.numberOfLines = usesFullPhoto || side != nil ? 2 : 1
        instructionLabel.textColor = .white
        instructionLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        instructionLabel.textAlignment = .center
        instructionLabel.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        instructionLabel.layer.cornerRadius = 16
        instructionLabel.clipsToBounds = true

        frameShapeControl.translatesAutoresizingMaskIntoConstraints = false
        frameShapeControl.selectedShape = framingOverlayView.frameShape
        frameShapeControl.onSelectionChanged = { [weak self] shape in
            self?.framingOverlayView.frameShape = shape
            self?.updateInstructionText(for: shape)
        }
        frameShapeControl.accessibilityLabel = String(localized: "Frame Shape")
        frameShapeControl.isHidden = usesFullPhoto

        zoomControlBackground.translatesAutoresizingMaskIntoConstraints = false
        zoomControlBackground.layer.cornerRadius = 22
        zoomControlBackground.clipsToBounds = true

        zoomSlider.translatesAutoresizingMaskIntoConstraints = false
        zoomSlider.minimumValue = 1
        zoomSlider.maximumValue = 1
        zoomSlider.minimumTrackTintColor = .white
        zoomSlider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.28)
        zoomSlider.accessibilityLabel = String(localized: "Zoom")
        zoomSlider.isEnabled = false
        zoomSlider.alpha = 0.45
        zoomSlider.addTarget(self, action: #selector(zoomChanged(_:)), for: .valueChanged)

        zoomValueLabel.translatesAutoresizingMaskIntoConstraints = false
        zoomValueLabel.text = "1.0×"
        zoomValueLabel.textColor = .white
        zoomValueLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        zoomValueLabel.textAlignment = .right
        zoomValueLabel.setContentHuggingPriority(.required, for: .horizontal)
        zoomValueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        zoomValueLabel.accessibilityElementsHidden = true

        framingOverlayView.translatesAutoresizingMaskIntoConstraints = false
        framingOverlayView.isUserInteractionEnabled = true
        framingOverlayView.isHidden = usesFullPhoto

        flatnessLevelView.translatesAutoresizingMaskIntoConstraints = false
        flatnessLevelView.isHidden = !showsFlatnessLevel

        previewView.addSubview(framingOverlayView)
        previewView.addSubview(flatnessLevelView)
        controlsView.addSubview(titleLabel)
        controlsView.addSubview(cancelButton)
        controlsView.addSubview(lightButton)
        controlsView.addSubview(frameShapeControl)
        controlsView.addSubview(lightStatusBackground)
        controlsView.addSubview(zoomControlBackground)
        controlsView.addSubview(zoomSlider)
        controlsView.addSubview(zoomValueLabel)
        controlsView.addSubview(instructionLabel)
        controlsView.addSubview(controlsBackgroundView)
        controlsView.addSubview(shutterButton)

        if let onPhotos {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: "photo.on.rectangle")
            config.title = String(localized: "Photos")
            config.imagePlacement = .top
            config.imagePadding = 5
            config.baseForegroundColor = .white
            config.contentInsets = .zero
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var updated = attributes
                updated.font = .systemFont(ofSize: 14, weight: .medium)
                return updated
            }
            let photos = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                guard let self, !self.isCapturing else { return }
                onPhotos()
            })
            photos.translatesAutoresizingMaskIntoConstraints = false
            controlsView.addSubview(photos)
            NSLayoutConstraint.activate([
                photos.leadingAnchor.constraint(equalTo: controlsBackgroundView.leadingAnchor, constant: 4),
                photos.trailingAnchor.constraint(equalTo: shutterButton.leadingAnchor, constant: -4),
                photos.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
                photos.heightAnchor.constraint(equalToConstant: 68)
            ])
        }

        NSLayoutConstraint.activate([
            framingOverlayView.leadingAnchor.constraint(equalTo: previewView.leadingAnchor),
            framingOverlayView.trailingAnchor.constraint(equalTo: previewView.trailingAnchor),
            framingOverlayView.topAnchor.constraint(equalTo: previewView.topAnchor),
            framingOverlayView.bottomAnchor.constraint(equalTo: previewView.bottomAnchor),

            flatnessLevelView.centerXAnchor.constraint(equalTo: previewView.centerXAnchor),
            flatnessLevelView.centerYAnchor.constraint(equalTo: previewView.centerYAnchor, constant: -20),
            flatnessLevelView.widthAnchor.constraint(equalToConstant: 120),
            flatnessLevelView.heightAnchor.constraint(equalToConstant: 112),

            shutterButton.widthAnchor.constraint(equalToConstant: 88),
            shutterButton.heightAnchor.constraint(equalToConstant: 88),
            shutterButton.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.bottomAnchor, constant: -28),

            controlsBackgroundView.leadingAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.leadingAnchor, constant: 40),
            controlsBackgroundView.trailingAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.trailingAnchor, constant: -40),
            controlsBackgroundView.bottomAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.bottomAnchor, constant: -28),
            controlsBackgroundView.heightAnchor.constraint(equalToConstant: 92),

            cancelButton.widthAnchor.constraint(equalToConstant: 48),
            cancelButton.heightAnchor.constraint(equalToConstant: 48),
            cancelButton.leadingAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            cancelButton.topAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.topAnchor, constant: 16),

            lightButton.widthAnchor.constraint(equalToConstant: 44),
            lightButton.heightAnchor.constraint(equalToConstant: 44),
            lightButton.trailingAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            lightButton.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),

            titleLabel.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: cancelButton.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: lightButton.leadingAnchor, constant: -8),

            frameShapeControl.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            frameShapeControl.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 26),
            frameShapeControl.widthAnchor.constraint(equalToConstant: 232),
            frameShapeControl.heightAnchor.constraint(equalToConstant: 32),

            lightStatusBackground.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            lightStatusBackground.bottomAnchor.constraint(equalTo: zoomControlBackground.topAnchor, constant: -10),
            lightStatusBackground.heightAnchor.constraint(equalToConstant: 30),

            lightStatusLabel.leadingAnchor.constraint(equalTo: lightStatusBackground.contentView.leadingAnchor, constant: 14),
            lightStatusLabel.trailingAnchor.constraint(equalTo: lightStatusBackground.contentView.trailingAnchor, constant: -14),
            lightStatusLabel.centerYAnchor.constraint(equalTo: lightStatusBackground.contentView.centerYAnchor),

            zoomControlBackground.widthAnchor.constraint(equalToConstant: 260),
            zoomControlBackground.heightAnchor.constraint(equalToConstant: 44),
            zoomControlBackground.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            zoomControlBackground.bottomAnchor.constraint(equalTo: controlsBackgroundView.topAnchor, constant: -12),

            zoomSlider.leadingAnchor.constraint(equalTo: zoomControlBackground.leadingAnchor, constant: 16),
            zoomSlider.centerYAnchor.constraint(equalTo: zoomControlBackground.centerYAnchor),
            zoomSlider.heightAnchor.constraint(equalToConstant: 32),

            zoomValueLabel.leadingAnchor.constraint(equalTo: zoomSlider.trailingAnchor, constant: 12),
            zoomValueLabel.trailingAnchor.constraint(equalTo: zoomControlBackground.trailingAnchor, constant: -14),
            zoomValueLabel.centerYAnchor.constraint(equalTo: zoomControlBackground.centerYAnchor),
            zoomValueLabel.widthAnchor.constraint(equalToConstant: 44),

            instructionLabel.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            instructionLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 188),
            instructionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: controlsView.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            instructionLabel.trailingAnchor.constraint(lessThanOrEqualTo: controlsView.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            instructionLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 32)
        ])

        if usesFullPhoto {
            switch captureMode {
            case .centering:
                instructionLabel.text = String(localized: "Hold phone flat above stamp — keep all four edges in view")
            case .perforation:
                instructionLabel.text = String(localized: "Hold flat — include stamp and reference coin or card")
            default:
                instructionLabel.text = String(localized: "Leave space between stamps and keep every edge in view")
            }
            instructionLabel.topAnchor.constraint(equalTo: cancelButton.bottomAnchor, constant: 12).isActive = true
        } else {
            updateInstructionText(for: framingOverlayView.frameShape)
            instructionLabel.topAnchor.constraint(equalTo: frameShapeControl.bottomAnchor, constant: 10).isActive = true
        }
    }

    private func startFlatnessMonitorIfNeeded() {
        guard showsFlatnessLevel, motionManager.isDeviceMotionAvailable else {
            flatnessLevelView.isHidden = true
            return
        }
        levelFeedbackGenerator.prepare()
        motionManager.deviceMotionUpdateInterval = 0.04
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let gravity = motion?.gravity else { return }
            let tiltRadians = atan2(hypot(gravity.x, gravity.y), abs(gravity.z))
            let tiltDegrees = tiltRadians * 180.0 / .pi
            let isLevel = tiltDegrees <= 3.5 && gravity.z < -0.5
            if isLevel && !self.wasCameraLevel {
                self.levelFeedbackGenerator.impactOccurred(intensity: 0.6)
            }
            self.wasCameraLevel = isLevel
            self.flatnessLevelView.update(gravityX: gravity.x, gravityY: gravity.y, tiltDegrees: tiltDegrees, isLevel: isLevel)
        }
    }

    private func updateInstructionText(for shape: StampCameraFrameShape) {
        if side == .back, !shape.usesFramingGuide {
            instructionLabel.text = String(localized: "Keep all four edges of the back in view")
        } else if let side, shape.usesFramingGuide {
            instructionLabel.text = side == .front
                ? String(localized: "Fit the entire front in the frame")
                : String(localized: "Fit the entire back in the frame")
        } else {
            instructionLabel.text = shape.instructionText
        }
    }

    @objc private func zoomChanged(_ sender: UISlider) {
        let requestedZoom = CGFloat(sender.value)
        updateZoomAccessibilityValue(requestedZoom)

        guard let camera = videoDevice else { return }
        sessionQueue.async {
            let zoom = min(max(requestedZoom, camera.minAvailableVideoZoomFactor), camera.maxAvailableVideoZoomFactor)
            do {
                try camera.lockForConfiguration()
                camera.videoZoomFactor = zoom
                camera.unlockForConfiguration()
            } catch {
                return
            }
        }
    }

    private func updateZoomAccessibilityValue(_ zoom: CGFloat) {
        let formattedZoom = String(format: "%.1f×", zoom)
        zoomSlider.accessibilityValue = formattedZoom
        zoomValueLabel.text = formattedZoom
    }

    @objc private func focusOnTap(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: previewView)
        guard let previewLayer else { return }
        focus(at: previewLayer.captureDevicePointConverted(fromLayerPoint: location))
    }

    @objc private func subjectAreaDidChange() {
        focus(at: CGPoint(x: 0.5, y: 0.5))
    }

    @objc private func toggleLightMode() {
        guard availableLightModes.count > 1 else { return }
        let currentIndex = availableLightModes.firstIndex(of: lightMode) ?? 0
        let nextMode = availableLightModes[(currentIndex + 1) % availableLightModes.count]
        applyLightMode(nextMode, announceStatus: true)
    }

    private func applyLightMode(_ mode: StampCameraLightMode, announceStatus: Bool) {
        lightMode = mode
        updateLightButtonAppearance()

        if announceStatus {
            UISelectionFeedbackGenerator().selectionChanged()
            showCameraStatus(mode.statusText)
        }

        let shouldEnableTorch = mode == .torch
        sessionQueue.async { [weak self] in
            guard let camera = self?.videoDevice else { return }
            let succeeded = Self.setTorch(enabled: shouldEnableTorch, on: camera)
            if shouldEnableTorch && !succeeded {
                DispatchQueue.main.async {
                    guard let self, self.lightMode == .torch else { return }
                    let fallbackMode: StampCameraLightMode = self.availableLightModes.contains(.flash) ? .flash : .off
                    self.lightMode = fallbackMode
                    self.updateLightButtonAppearance()
                    if announceStatus {
                        self.showCameraStatus(fallbackMode.statusText)
                    }
                }
            }
        }
    }

    private func updateLightButtonAppearance() {
        let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        lightButton.setImage(UIImage(systemName: lightMode.symbolName, withConfiguration: symbolConfiguration), for: .normal)
        lightButton.accessibilityValue = lightMode.statusText

        if lightMode.isActive {
            lightButton.backgroundColor = .systemYellow
            lightButton.tintColor = .black
            lightButton.layer.borderColor = UIColor.clear.cgColor
            lightButton.layer.borderWidth = 0
        } else {
            lightButton.backgroundColor = UIColor.black.withAlphaComponent(0.38)
            lightButton.tintColor = .white
            lightButton.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
            lightButton.layer.borderWidth = 1
        }
    }

    private func showCameraStatus(_ text: String) {
        lightStatusHideWorkItem?.cancel()
        lightStatusLabel.text = text
        UIView.animate(withDuration: 0.18) {
            self.lightStatusBackground.alpha = 1
        }

        let hideWorkItem = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.25) {
                self?.lightStatusBackground.alpha = 0
            }
        }
        lightStatusHideWorkItem = hideWorkItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: hideWorkItem)
    }

    @objc private func handleAppWillResignActive() {
        guard lightMode == .torch else { return }
        lightMode = .off
        updateLightButtonAppearance()
        sessionQueue.async { [weak self] in
            guard let camera = self?.videoDevice else { return }
            Self.setTorch(enabled: false, on: camera)
        }
    }

    @objc private func capturePhoto() {
        guard !isCapturing, photoOutput.connection(with: .video)?.isActive == true else { return }
        view.layoutIfNeeded()
        let frame: StampCaptureFrame
        if captureMode == .identification {
            guard let previewLayer, !previewLayer.bounds.isEmpty else {
                showCameraStatus(String(localized: "Retake Photo"))
                return
            }
            if framingOverlayView.frameShape.usesFramingGuide {
                let guide = previewLayer.convert(framingOverlayView.framingRect, from: framingOverlayView.layer)
                frame = .guide(guide, preview: previewLayer.bounds)
            } else {
                frame = .fullCanvas(preview: previewLayer.bounds)
            }
        } else {
            frame = .unframedTool
        }
        isCapturing = true
        let settings = AVCapturePhotoSettings()
        if lightMode == .flash, photoOutput.supportedFlashModes.contains(.on) {
            settings.flashMode = .on
        } else if photoOutput.supportedFlashModes.contains(.off) {
            settings.flashMode = .off
        }
        if let connection = photoOutput.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = currentVideoOrientation
        }
        // A subsequent rotation or frame change must not affect this exposure.
        captureFrames[settings.uniqueID] = frame
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    @objc private func cancel() {
        guard !isCapturing else { return }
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
        let id = photo.resolvedSettings.uniqueID
        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            DispatchQueue.main.async {
                self.isCapturing = false
                self.captureFrames[id] = nil
            }
            return
        }

        let normalized = image.normalizedForStampCapture()
        DispatchQueue.main.async {
            guard !self.hasLeftCamera else { return }
            guard let frame = self.captureFrames.removeValue(forKey: id),
                  let photo = frame.image(from: normalized) else {
                // Never substitute an uncropped photo when the guide is unavailable.
                self.isCapturing = false
                self.showCameraStatus(String(localized: "Retake Photo"))
                return
            }
            if self.saveCapturesToPhotoLibrary {
                PHPhotoLibrary.shared().performChanges {
                    if case .unframedTool = frame {
                        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                    } else {
                        PHAssetChangeRequest.creationRequestForAsset(from: photo)
                    }
                }
            }
            self.onImage(photo, frame.allowsMultiple)
        }
    }
}

private enum StampCameraLightMode: Equatable {
    case off
    case torch
    case flash

    var symbolName: String {
        switch self {
        case .off:
            return "bolt.slash.fill"
        case .torch:
            return "flashlight.on.fill"
        case .flash:
            return "bolt.fill"
        }
    }

    var statusText: String {
        switch self {
        case .off:
            return String(localized: "Light Off")
        case .torch:
            return String(localized: "Torch On")
        case .flash:
            return String(localized: "Flash On")
        }
    }

    var isActive: Bool {
        self != .off
    }
}

private enum StampCameraFrameShape: String, CaseIterable {
    case landscape
    case portrait
    case square
    case fullCanvas

    static let storageKey = "stampCameraFrameShape"

    static var saved: StampCameraFrameShape {
        guard let rawValue = UserDefaults.standard.string(forKey: storageKey),
              let shape = StampCameraFrameShape(rawValue: rawValue) else {
            return .portrait
        }
        return shape
    }

    var aspectRatio: CGFloat {
        switch self {
        case .landscape:
            return 16 / 9
        case .portrait:
            return 3 / 4
        case .square:
            return 1
        case .fullCanvas:
            return 0
        }
    }

    var usesFramingGuide: Bool {
        self != .fullCanvas
    }

    var accessibilityLabel: String {
        switch self {
        case .landscape:
            return String(localized: "Landscape frame")
        case .portrait:
            return String(localized: "Portrait frame")
        case .square:
            return String(localized: "Square frame")
        case .fullCanvas:
            return String(localized: "Multiple stamps full canvas")
        }
    }

    var iconImage: UIImage {
        if self == .fullCanvas {
            return UIImage(systemName: "square.grid.2x2") ?? UIImage()
        }

        let canvasSize = CGSize(width: 36, height: 24)
        let maximumSize = CGSize(width: 28, height: 18)
        let iconSize = fittedSize(for: aspectRatio, in: maximumSize)
        let iconRect = CGRect(
            x: (canvasSize.width - iconSize.width) / 2,
            y: (canvasSize.height - iconSize.height) / 2,
            width: iconSize.width,
            height: iconSize.height
        )

        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        return renderer.image { _ in
            UIColor.white.setStroke()
            let path = UIBezierPath(roundedRect: iconRect, cornerRadius: 2)
            path.lineWidth = 2
            path.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }

    var instructionText: String {
        switch self {
        case .fullCanvas:
            return String(localized: "Capture multiple stamps")
        default:
            return String(localized: "Center stamp in the frame")
        }
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }

    private func fittedSize(for aspectRatio: CGFloat, in maxSize: CGSize) -> CGSize {
        guard aspectRatio > 0 else { return maxSize }
        let availableRatio = maxSize.width / maxSize.height
        if availableRatio > aspectRatio {
            return CGSize(width: maxSize.height * aspectRatio, height: maxSize.height)
        }
        return CGSize(width: maxSize.width, height: maxSize.width / aspectRatio)
    }
}

private final class StampCameraFrameShapeControl: UIControl {
    var selectedShape: StampCameraFrameShape = .saved {
        didSet {
            updateSelection()
        }
    }
    var onSelectionChanged: ((StampCameraFrameShape) -> Void)?

    private let stackView = UIStackView()
    private var buttons: [UIButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        backgroundColor = UIColor.black.withAlphaComponent(0.32)
        layer.cornerRadius = 16
        clipsToBounds = true

        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .horizontal
        stackView.distribution = .fillEqually
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3)
        ])

        buttons = StampCameraFrameShape.allCases.map { shape in
            let button = UIButton(type: .system)
            button.tintColor = .white
            button.layer.cornerRadius = 13
            button.clipsToBounds = true
            button.setImage(shape.iconImage, for: .normal)
            button.accessibilityLabel = shape.accessibilityLabel
            button.addAction(UIAction { [weak self] _ in
                self?.select(shape)
            }, for: .touchUpInside)
            stackView.addArrangedSubview(button)
            return button
        }

        updateSelection()
    }

    private func select(_ shape: StampCameraFrameShape) {
        selectedShape = shape
        onSelectionChanged?(shape)
        sendActions(for: .valueChanged)
    }

    private func updateSelection() {
        for (index, shape) in StampCameraFrameShape.allCases.enumerated() {
            let isSelected = shape == selectedShape
            buttons[index].backgroundColor = isSelected ? .white : .clear
            buttons[index].tintColor = isSelected ? .black : .white
        }
    }
}

private final class StampCameraFramingOverlayView: UIView {
    private let dimmingLayer = CAShapeLayer()
    private let cornerLayer = CAShapeLayer()
    private var customGuide: (rect: CGRect, area: CGRect)?
    var controlsAreSeparate = false {
        didSet { if oldValue != controlsAreSeparate { setNeedsLayout() } }
    }
    var captureArea: ClosedRange<CGFloat>? {
        didSet { if oldValue != captureArea { setNeedsLayout() } }
    }
    private var dragMode: DragMode?
    private var dragStartRect: CGRect = .zero
    var frameShape: StampCameraFrameShape = .saved {
        didSet {
            frameShape.save()
            customGuide = nil
            setNeedsLayout()
        }
    }

    var framingRect: CGRect {
        guard frameShape.usesFramingGuide else { return bounds }
        guard let customGuide else { return defaultFramingRect }
        return Self.projectGuide(customGuide.rect, from: customGuide.area, to: guideAreaRect)
    }

    // Reproject from the last user adjustment, never from an intermediate
    // layout pass. Center and size are relative to the usable viewfinder.
    static func projectGuide(_ rect: CGRect, from old: CGRect, to new: CGRect) -> CGRect {
        guard !old.isEmpty, !new.isEmpty else { return rect }
        let scale = min(new.width / old.width, new.height / old.height)
        let width = rect.width * scale
        let height = rect.height * scale
        return CGRect(
            x: new.minX + (rect.midX - old.minX) / old.width * new.width - width / 2,
            y: new.minY + (rect.midY - old.minY) / old.height * new.height - height / 2,
            width: width, height: height
        ).clamped(to: new)
    }

    private var defaultFramingRect: CGRect {
        let guideArea = guideAreaRect
        let maxSize = CGSize(
            width: guideArea.width * 0.9,
            height: guideArea.height
        )
        let guideSize = fittedSize(for: frameShape.aspectRatio, in: maxSize)
        let origin = CGPoint(
            x: guideArea.midX - guideSize.width / 2,
            y: guideArea.midY - guideSize.height / 2
        )
        return CGRect(origin: origin, size: guideSize).clamped(to: guideArea)
    }

    private var guideAreaRect: CGRect {
        let safe = bounds.inset(by: safeAreaInsets)
        let top = captureArea.map { $0.lowerBound - safe.minY } ?? (controlsAreSeparate ? 20 : min(116, safe.height * 0.3))
        let bottom = captureArea.map { safe.maxY - $0.upperBound } ?? (controlsAreSeparate ? 20 : min(142, safe.height * 0.36))
        return CGRect(x: safe.minX + safe.width * 0.05, y: safe.minY + top,
                      width: max(1, safe.width * 0.9), height: max(1, safe.height - top - bottom))
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayers()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updatePaths()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard frameShape.usesFramingGuide else { return false }
        let guideRect = framingRect
        if guideRect.insetBy(dx: -handleHitSize, dy: -handleHitSize).contains(point) {
            return true
        }
        return false
    }

    private func configureLayers() {
        backgroundColor = .clear
        dimmingLayer.fillRule = .evenOdd
        dimmingLayer.fillColor = UIColor.black.withAlphaComponent(0.48).cgColor
        layer.addSublayer(dimmingLayer)

        cornerLayer.fillColor = nil
        cornerLayer.strokeColor = UIColor.white.withAlphaComponent(0.88).cgColor
        cornerLayer.lineWidth = 3
        cornerLayer.lineCap = .round
        cornerLayer.lineJoin = .round
        layer.addSublayer(cornerLayer)

        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        addGestureRecognizer(panGesture)
    }

    private func updatePaths() {
        dimmingLayer.frame = bounds
        cornerLayer.frame = bounds

        guard frameShape.usesFramingGuide else {
            dimmingLayer.path = nil
            cornerLayer.path = nil
            return
        }

        let guideRect = framingRect
        let dimmingPath = UIBezierPath(rect: bounds)
        dimmingPath.append(UIBezierPath(roundedRect: guideRect, cornerRadius: 14))
        dimmingLayer.path = dimmingPath.cgPath

        let cornerLength = min(42, guideRect.width * 0.18)
        let cornerPath = UIBezierPath()

        cornerPath.move(to: CGPoint(x: guideRect.minX, y: guideRect.minY + cornerLength))
        cornerPath.addLine(to: CGPoint(x: guideRect.minX, y: guideRect.minY))
        cornerPath.addLine(to: CGPoint(x: guideRect.minX + cornerLength, y: guideRect.minY))

        cornerPath.move(to: CGPoint(x: guideRect.maxX - cornerLength, y: guideRect.minY))
        cornerPath.addLine(to: CGPoint(x: guideRect.maxX, y: guideRect.minY))
        cornerPath.addLine(to: CGPoint(x: guideRect.maxX, y: guideRect.minY + cornerLength))

        cornerPath.move(to: CGPoint(x: guideRect.minX, y: guideRect.maxY - cornerLength))
        cornerPath.addLine(to: CGPoint(x: guideRect.minX, y: guideRect.maxY))
        cornerPath.addLine(to: CGPoint(x: guideRect.minX + cornerLength, y: guideRect.maxY))

        cornerPath.move(to: CGPoint(x: guideRect.maxX - cornerLength, y: guideRect.maxY))
        cornerPath.addLine(to: CGPoint(x: guideRect.maxX, y: guideRect.maxY))
        cornerPath.addLine(to: CGPoint(x: guideRect.maxX, y: guideRect.maxY - cornerLength))

        cornerLayer.path = cornerPath.cgPath
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard frameShape.usesFramingGuide else { return }
        let location = gesture.location(in: self)

        switch gesture.state {
        case .began:
            dragStartRect = framingRect
            dragMode = dragMode(at: location, in: dragStartRect)
        case .changed:
            guard let dragMode else { return }
            let rect: CGRect
            switch dragMode {
            case .move:
                let translation = gesture.translation(in: self)
                rect = dragStartRect.offsetBy(dx: translation.x, dy: translation.y).clamped(to: guideAreaRect)
            case .resize(let handle):
                rect = resizedRect(from: dragStartRect, handle: handle, location: location)
            }
            customGuide = (rect, guideAreaRect)
            setNeedsLayout()
        case .ended, .cancelled, .failed:
            dragMode = nil
        default:
            break
        }
    }

    private func dragMode(at point: CGPoint, in rect: CGRect) -> DragMode? {
        if let handle = FrameHandle.allCases.first(where: { $0.hitRect(in: rect, size: handleHitSize).contains(point) }) {
            return .resize(handle)
        }
        if rect.contains(point) {
            return .move
        }
        return nil
    }

    private func resizedRect(from startRect: CGRect, handle: FrameHandle, location: CGPoint) -> CGRect {
        let anchor = handle.oppositePoint(in: startRect)
        let aspectRatio = frameShape.aspectRatio
        let maxSize = maximumSize(from: anchor, handle: handle)
        let minimumWidth = min(minimumFrameWidth, maxSize.width)
        let minimumHeight = min(minimumWidth / aspectRatio, maxSize.height)

        var width = min(max(abs(location.x - anchor.x), minimumWidth), maxSize.width)
        var height = width / aspectRatio
        let requestedHeight = min(max(abs(location.y - anchor.y), minimumHeight), maxSize.height)

        if requestedHeight * aspectRatio <= maxSize.width, requestedHeight > height {
            height = requestedHeight
            width = height * aspectRatio
        }

        if height > maxSize.height {
            height = maxSize.height
            width = height * aspectRatio
        }

        return handle.rect(anchor: anchor, size: CGSize(width: width, height: height))
            .clamped(to: guideAreaRect)
    }

    private func maximumSize(from anchor: CGPoint, handle: FrameHandle) -> CGSize {
        let guideArea = guideAreaRect
        let rawSize: CGSize
        switch handle {
        case .topLeft:
            rawSize = CGSize(width: anchor.x - guideArea.minX, height: anchor.y - guideArea.minY)
        case .topRight:
            rawSize = CGSize(width: guideArea.maxX - anchor.x, height: anchor.y - guideArea.minY)
        case .bottomLeft:
            rawSize = CGSize(width: anchor.x - guideArea.minX, height: guideArea.maxY - anchor.y)
        case .bottomRight:
            rawSize = CGSize(width: guideArea.maxX - anchor.x, height: guideArea.maxY - anchor.y)
        }

        var width = max(rawSize.width, 1)
        var height = max(rawSize.height, 1)
        let aspectRatio = frameShape.aspectRatio
        if width / height > aspectRatio {
            width = height * aspectRatio
        } else {
            height = width / aspectRatio
        }
        return CGSize(width: width, height: height)
    }

    private func fittedSize(for aspectRatio: CGFloat, in maxSize: CGSize) -> CGSize {
        guard aspectRatio > 0 else { return maxSize }
        let availableRatio = maxSize.width / maxSize.height
        if availableRatio > aspectRatio {
            return CGSize(width: maxSize.height * aspectRatio, height: maxSize.height)
        }
        return CGSize(width: maxSize.width, height: maxSize.width / aspectRatio)
    }

    private let minimumFrameWidth: CGFloat = 96
    private let handleHitSize: CGFloat = 58
}

private enum DragMode {
    case move
    case resize(FrameHandle)
}

private enum FrameHandle: CaseIterable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    func hitRect(in rect: CGRect, size: CGFloat) -> CGRect {
        let point = position(in: rect)
        return CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)
    }

    func position(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft:
            return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight:
            return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft:
            return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight:
            return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    func oppositePoint(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft:
            return CGPoint(x: rect.maxX, y: rect.maxY)
        case .topRight:
            return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomLeft:
            return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomRight:
            return CGPoint(x: rect.minX, y: rect.minY)
        }
    }

    func rect(anchor: CGPoint, size: CGSize) -> CGRect {
        switch self {
        case .topLeft:
            return CGRect(x: anchor.x - size.width, y: anchor.y - size.height, width: size.width, height: size.height)
        case .topRight:
            return CGRect(x: anchor.x, y: anchor.y - size.height, width: size.width, height: size.height)
        case .bottomLeft:
            return CGRect(x: anchor.x - size.width, y: anchor.y, width: size.width, height: size.height)
        case .bottomRight:
            return CGRect(x: anchor.x, y: anchor.y, width: size.width, height: size.height)
        }
    }
}

private extension CGRect {
    func clamped(to bounds: CGRect) -> CGRect {
        let resolvedWidth = min(width, bounds.width)
        let resolvedHeight = min(height, bounds.height)
        return CGRect(
            x: min(max(minX, bounds.minX), bounds.maxX - resolvedWidth),
            y: min(max(minY, bounds.minY), bounds.maxY - resolvedHeight),
            width: resolvedWidth,
            height: resolvedHeight
        )
    }
}

private final class StampCameraFlatnessLevelView: UIView {
    private let outerRing = CAShapeLayer()
    private let fixedCross = CAShapeLayer()
    private let movingCross = CAShapeLayer()
    private let badgeBackground = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let statusLabel = UILabel()

    private var currentOffset: CGPoint = .zero
    private var isCurrentlyLevel = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear

        outerRing.fillColor = UIColor.clear.cgColor
        outerRing.strokeColor = UIColor.white.withAlphaComponent(0.65).cgColor
        outerRing.lineWidth = 1.6
        layer.addSublayer(outerRing)

        fixedCross.strokeColor = UIColor.white.withAlphaComponent(0.75).cgColor
        fixedCross.lineWidth = 1.6
        fixedCross.lineCap = .round
        layer.addSublayer(fixedCross)

        movingCross.strokeColor = UIColor.systemYellow.cgColor
        movingCross.lineWidth = 2.2
        movingCross.lineCap = .round
        layer.addSublayer(movingCross)

        badgeBackground.translatesAutoresizingMaskIntoConstraints = false
        badgeBackground.layer.cornerRadius = 11
        badgeBackground.clipsToBounds = true
        addSubview(badgeBackground)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        statusLabel.textColor = .white
        statusLabel.textAlignment = .center
        statusLabel.text = String(localized: "Level")
        badgeBackground.contentView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            badgeBackground.centerXAnchor.constraint(equalTo: centerXAnchor),
            badgeBackground.bottomAnchor.constraint(equalTo: bottomAnchor),
            badgeBackground.heightAnchor.constraint(equalToConstant: 22),
            statusLabel.leadingAnchor.constraint(equalTo: badgeBackground.contentView.leadingAnchor, constant: 10),
            statusLabel.trailingAnchor.constraint(equalTo: badgeBackground.contentView.trailingAnchor, constant: -10),
            statusLabel.centerYAnchor.constraint(equalTo: badgeBackground.contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let center = CGPoint(x: bounds.midX, y: 38)
        let ringRadius: CGFloat = 30
        outerRing.path = UIBezierPath(
            arcCenter: center,
            radius: ringRadius,
            startAngle: 0,
            endAngle: .pi * 2,
            clockwise: true
        ).cgPath

        let crossLen: CGFloat = 10
        let fixedPath = UIBezierPath()
        fixedPath.move(to: CGPoint(x: center.x - crossLen, y: center.y))
        fixedPath.addLine(to: CGPoint(x: center.x + crossLen, y: center.y))
        fixedPath.move(to: CGPoint(x: center.x, y: center.y - crossLen))
        fixedPath.addLine(to: CGPoint(x: center.x, y: center.y + crossLen))
        fixedCross.path = fixedPath.cgPath

        redrawMovingCross(center: center)
    }

    func update(gravityX: Double, gravityY: Double, tiltDegrees: Double, isLevel: Bool) {
        isCurrentlyLevel = isLevel
        let maxShift: CGFloat = 26
        let rawX = CGFloat(gravityX) * 110
        let rawY = CGFloat(-gravityY) * 110
        let dist = hypot(rawX, rawY)
        if dist > maxShift, dist > 0 {
            let scale = maxShift / dist
            currentOffset = CGPoint(x: rawX * scale, y: rawY * scale)
        } else {
            currentOffset = isLevel ? .zero : CGPoint(x: rawX, y: rawY)
        }

        let accent: UIColor = isLevel ? .systemGreen : (tiltDegrees <= 8 ? .systemYellow : .systemOrange)
        outerRing.strokeColor = isLevel ? UIColor.systemGreen.withAlphaComponent(0.95).cgColor : UIColor.white.withAlphaComponent(0.6).cgColor
        fixedCross.strokeColor = isLevel ? UIColor.systemGreen.cgColor : UIColor.white.withAlphaComponent(0.75).cgColor
        movingCross.strokeColor = accent.cgColor
        statusLabel.textColor = isLevel ? .systemGreen : .white
        if isLevel {
            statusLabel.text = String(localized: "Level")
        } else {
            statusLabel.text = String(localized: "Tilt \(Int(tiltDegrees.rounded()))°")
        }

        let center = CGPoint(x: bounds.midX, y: 38)
        redrawMovingCross(center: center)
    }

    private func redrawMovingCross(center: CGPoint) {
        let pt = CGPoint(x: center.x + currentOffset.x, y: center.y + currentOffset.y)
        let len: CGFloat = 10
        let path = UIBezierPath()
        path.move(to: CGPoint(x: pt.x - len, y: pt.y))
        path.addLine(to: CGPoint(x: pt.x + len, y: pt.y))
        path.move(to: CGPoint(x: pt.x, y: pt.y - len))
        path.addLine(to: CGPoint(x: pt.x, y: pt.y + len))
        movingCross.path = path.cgPath
    }
}
