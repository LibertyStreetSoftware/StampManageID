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
    var onMultiStampImage: ((UIImage) -> Void)?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIViewController {
        if source == .camera, UIImagePickerController.isSourceTypeAvailable(.camera) {
            return StampCameraViewController(
                saveCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                onImage: { pickedImage in
                    image = pickedImage.normalizedForStampCapture()
                    dismiss()
                },
                onMultiStampImage: { pickedImage in
                    let normalizedImage = pickedImage.normalizedForStampCapture()
                    if let onMultiStampImage {
                        onMultiStampImage(normalizedImage)
                    } else {
                        image = normalizedImage
                    }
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
    private let onMultiStampImage: (UIImage) -> Void
    private let onCancel: () -> Void
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var videoDevice: AVCaptureDevice?
    private let framingOverlayView = StampCameraFramingOverlayView()
    private let instructionLabel = UILabel()
    private let titleLabel = UILabel()
    private let frameShapeControl = StampCameraFrameShapeControl()

    init(saveCapturesToPhotoLibrary: Bool, onImage: @escaping (UIImage) -> Void, onMultiStampImage: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
        self.saveCapturesToPhotoLibrary = saveCapturesToPhotoLibrary
        self.onImage = onImage
        self.onMultiStampImage = onMultiStampImage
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
        framingOverlayView.frame = view.bounds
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
        let controlsBackgroundView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        controlsBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        controlsBackgroundView.layer.cornerRadius = 22
        controlsBackgroundView.clipsToBounds = true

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

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "Identify a stamp"
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textAlignment = .center

        instructionLabel.translatesAutoresizingMaskIntoConstraints = false
        instructionLabel.text = "Center stamp in the frame"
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
        frameShapeControl.accessibilityLabel = "Frame Shape"

        framingOverlayView.translatesAutoresizingMaskIntoConstraints = false
        framingOverlayView.isUserInteractionEnabled = false

        view.addSubview(framingOverlayView)
        view.addSubview(titleLabel)
        view.addSubview(cancelButton)
        view.addSubview(frameShapeControl)
        view.addSubview(instructionLabel)
        view.addSubview(controlsBackgroundView)
        view.addSubview(shutterButton)

        NSLayoutConstraint.activate([
            framingOverlayView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            framingOverlayView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            framingOverlayView.topAnchor.constraint(equalTo: view.topAnchor),
            framingOverlayView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            shutterButton.widthAnchor.constraint(equalToConstant: 76),
            shutterButton.heightAnchor.constraint(equalToConstant: 76),
            shutterButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),

            controlsBackgroundView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 40),
            controlsBackgroundView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -40),
            controlsBackgroundView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            controlsBackgroundView.heightAnchor.constraint(equalToConstant: 92),

            cancelButton.widthAnchor.constraint(equalToConstant: 48),
            cancelButton.heightAnchor.constraint(equalToConstant: 48),
            cancelButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            cancelButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),

            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),

            frameShapeControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            frameShapeControl.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 26),
            frameShapeControl.widthAnchor.constraint(equalToConstant: 232),
            frameShapeControl.heightAnchor.constraint(equalToConstant: 32),

            instructionLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            instructionLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 36),
            instructionLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 188),
            instructionLabel.heightAnchor.constraint(equalToConstant: 32)
        ])

        updateInstructionText(for: framingOverlayView.frameShape)
    }

    private func updateInstructionText(for shape: StampCameraFrameShape) {
        instructionLabel.text = shape.instructionText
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

        let normalizedImage = image.normalizedForStampCapture()
        if framingOverlayView.frameShape == .fullCanvas {
            onMultiStampImage(normalizedImage)
            return
        }

        onImage(cropImageToFramingGuide(normalizedImage))
    }

    private func cropImageToFramingGuide(_ image: UIImage) -> UIImage {
        guard framingOverlayView.frameShape.usesFramingGuide else { return image }
        guard let previewLayer else { return image }
        let guideRect = framingOverlayView.framingRect
        let previewBounds = previewLayer.bounds
        let scale = max(
            previewBounds.width / image.size.width,
            previewBounds.height / image.size.height
        )
        let scaledImageSize = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale
        )
        let imageOriginInPreview = CGPoint(
            x: (previewBounds.width - scaledImageSize.width) / 2,
            y: (previewBounds.height - scaledImageSize.height) / 2
        )
        let imageCropRect = CGRect(
            x: (guideRect.minX - imageOriginInPreview.x) / scale,
            y: (guideRect.minY - imageOriginInPreview.y) / scale,
            width: guideRect.width / scale,
            height: guideRect.height / scale
        )
        return image.croppedToImageRect(imageCropRect) ?? image
    }

    private func savePhotoToLibrary(_ data: Data) {
        PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }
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
            return "Landscape frame"
        case .portrait:
            return "Portrait frame"
        case .square:
            return "Square frame"
        case .fullCanvas:
            return "Multiple stamps full canvas"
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
            return "Capture multiple stamps"
        default:
            return "Center stamp in the frame"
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
    var frameShape: StampCameraFrameShape = .saved {
        didSet {
            frameShape.save()
            setNeedsLayout()
        }
    }

    var framingRect: CGRect {
        guard frameShape.usesFramingGuide else { return bounds }

        let topLimit = safeAreaInsets.top + 116
        let bottomLimit = bounds.height - safeAreaInsets.bottom - 142
        let availableHeight = max(bottomLimit - topLimit, 180)
        let maxSize = CGSize(
            width: max(bounds.width * 0.9, 180),
            height: availableHeight
        )
        let guideSize = fittedSize(for: frameShape.aspectRatio, in: maxSize)
        let origin = CGPoint(
            x: (bounds.width - guideSize.width) / 2,
            y: topLimit + (availableHeight - guideSize.height) / 2
        )
        return CGRect(origin: origin, size: guideSize)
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

    private func fittedSize(for aspectRatio: CGFloat, in maxSize: CGSize) -> CGSize {
        guard aspectRatio > 0 else { return maxSize }
        let availableRatio = maxSize.width / maxSize.height
        if availableRatio > aspectRatio {
            return CGSize(width: maxSize.height * aspectRatio, height: maxSize.height)
        }
        return CGSize(width: maxSize.width, height: maxSize.width / aspectRatio)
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

    func croppedToImageRect(_ imageRect: CGRect) -> UIImage? {
        guard let cgImage else { return nil }
        let pixelWidth = CGFloat(cgImage.width)
        let pixelHeight = CGFloat(cgImage.height)
        let cropRect = CGRect(
            x: imageRect.minX * scale,
            y: imageRect.minY * scale,
            width: imageRect.width * scale,
            height: imageRect.height * scale
        )
        .integral
        .intersection(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))

        guard !cropRect.isNull,
              cropRect.width > 1,
              cropRect.height > 1,
              let croppedCGImage = cgImage.cropping(to: cropRect) else {
            return nil
        }

        return UIImage(cgImage: croppedCGImage, scale: scale, orientation: .up)
    }
}
