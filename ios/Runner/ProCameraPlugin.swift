import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Flutter
import Foundation
import ImageIO
import Metal
import UIKit

final class ProCameraPlugin: NSObject,
    FlutterPlugin,
    FlutterStreamHandler,
    FlutterTexture,
    AVCaptureVideoDataOutputSampleBufferDelegate,
    AVCapturePhotoCaptureDelegate,
    AVCaptureFileOutputRecordingDelegate
{
    private let textureRegistry: FlutterTextureRegistry
    private let audioPool: CameraAudioPool
    private let stateLock = NSLock()
    private var textureId: Int64 = -1
    private var eventSink: FlutterEventSink?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.kinetik.camera.session")
    private let videoOutputQueue = DispatchQueue(label: "com.kinetik.camera.video")

    private var videoDevice: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()

    private var latestPixelBuffer: CVPixelBuffer?
    private var pendingFrameNotify: Bool = false
    private let bufferLock = NSLock()

    // Live Metal CoreImage LUT & color grading pipeline
    private lazy var ciContext: CIContext = {
        if let dev = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: dev, options: [.cacheIntermediates: false])
        }
        return CIContext(options: [.cacheIntermediates: false])
    }()
    private let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    // Recycled downscaled BGRA pool (videoOutputQueue-confined)
    private var outputPool: CVPixelBufferPool?
    private var outputPoolWidth: Int = 0
    private var outputPoolHeight: Int = 0

    // Live look state & 3D LUT cache
    private struct LiveLookParams {
        var lutKey: String = "zero"
        var lutSize: Int = 33
        var intensity: Double = 0.0
        var contrast: Double = 1.0
        var saturation: Double = 1.0
        var temperature: Double = 0.0
        var tint: Double = 0.0
        var vignette: Double = 0.0
        var highlights: Double = 0.0
        var shadows: Double = 0.0
    }
    private let lookLock = NSLock()
    private var lutCubeCache: [String: Data] = [:]
    private var activeLook = LiveLookParams()

    private var discoveredLenses: [[String: Any]] = []
    private var devicesById: [String: AVCaptureDevice] = [:]
    private var currentLensId: String = ""

    // Camera settings state
    private var exposureMode: String = "auto" // auto | manual | shutterPriority | isoPriority
    private var evBias: Float = 0.0
    private var manualIso: Float = 200.0
    private var manualShutterNs: Int64 = 8_333_333
    private var wbAuto: Bool = true
    private var wbKelvin: Float = 5500.0
    private var wbTint: Float = 0.0
    private var focusAuto: Bool = true
    private var manualFocusNormalized: Float = 0.75
    private var flashMode: String = "off"
    private var currentZoom: CGFloat = 1.0
    private var baselineExposureProduct: Double?

    // Telemetry state
    private var telemetryEnabled: Bool = false
    private var frameCounter: Int = 0
    private var lastSceneLuma: Double = 0.45

    // Capture callbacks (serialized on sessionQueue)
    private var pendingPhotoResult: FlutterResult?
    private var capturedPhotoPaths: [String] = []
    private var capturedRawPaths: [String] = []
    private var expectedPhotoCount: Int = 1
    private var receivedProcessedCount: Int = 0
    private var receivedRawCount: Int = 0
    private var expectRawCapture: Bool = false

    // Video recording (serialized on sessionQueue except videoStartDate/isRecordingAudio read on timer)
    private var videoStartDate: Date?
    private var isRecordingAudio: Bool = false
    private var pendingVideoStartResult: FlutterResult?
    private var videoFinishResult: FlutterResult?
    private var audioMeterTimer: Timer?

    // Volume shutter observer
    private var isVolumeShutterEnabled: Bool = true
    private var volumeObserver: NSKeyValueObservation?
    private var lastVolume: Float = AVAudioSession.sharedInstance().outputVolume

    // App lifecycle & capture session interruption observers
    private var lifecycleObservers: [NSObjectProtocol] = []

    static func register(with registrar: FlutterPluginRegistrar) {
        let instance = ProCameraPlugin(registrar: registrar)
        let methodChannel = FlutterMethodChannel(
            name: "com.kinetik.camera/engine",
            binaryMessenger: registrar.messenger()
        )
        let eventChannel = FlutterEventChannel(
            name: "com.kinetik.camera/telemetry",
            binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(instance, channel: methodChannel)
        eventChannel.setStreamHandler(instance)
    }

    init(registrar: FlutterPluginRegistrar) {
        self.textureRegistry = registrar.textures()
        self.audioPool = CameraAudioPool(registrar: registrar)
        super.init()
        setupVolumeObserver()
        setupLifecycleObservers()
    }

    deinit {
        removeLifecycleObservers()
        volumeObserver?.invalidate()
        audioMeterTimer?.invalidate()
    }

    private func setupLifecycleObservers() {
        stateLock.lock()
        let alreadyRegistered = !lifecycleObservers.isEmpty
        stateLock.unlock()
        if alreadyRegistered { return }

        let center = NotificationCenter.default
        let resumeHandler: (Notification) -> Void = { [weak self] _ in
            guard let self = self else { return }
            self.sessionQueue.async { [weak self] in
                guard let self = self else { return }
                if self.videoInput != nil && !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }

        let newTokens: [NSObjectProtocol] = [
            center.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: nil,
                using: resumeHandler
            ),
            center.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: nil,
                using: resumeHandler
            ),
            center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                guard let self = self else { return }
                self.sessionQueue.async { [weak self] in
                    guard let self = self else { return }
                    if !self.movieOutput.isRecording && self.session.isRunning {
                        self.session.stopRunning()
                    }
                }
            },
            center.addObserver(
                forName: AVCaptureSession.interruptionEndedNotification,
                object: session,
                queue: nil,
                using: resumeHandler
            ),
        ]

        stateLock.lock()
        if lifecycleObservers.isEmpty {
            lifecycleObservers = newTokens
        } else {
            for token in newTokens {
                center.removeObserver(token)
            }
        }
        stateLock.unlock()
    }

    private func removeLifecycleObservers() {
        stateLock.lock()
        let tokens = lifecycleObservers
        lifecycleObservers.removeAll()
        stateLock.unlock()
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func setupVolumeObserver() {
        let session = AVAudioSession.sharedInstance()
        stateLock.lock()
        lastVolume = session.outputVolume
        stateLock.unlock()
        volumeObserver = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let self = self, let newVal = change.newValue else { return }
            self.stateLock.lock()
            let enabled = self.isVolumeShutterEnabled
            let prev = self.lastVolume
            let shouldEmit = enabled && abs(newVal - prev) > 0.001
            self.lastVolume = newVal
            self.stateLock.unlock()

            if shouldEmit {
                DispatchQueue.main.async {
                    self.eventSink?(["type": "volumeShutter"])
                }
            }
        }
    }

    // MARK: - FlutterStreamHandler

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        return nil
    }

    // MARK: - FlutterTexture

    func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
        bufferLock.lock()
        defer { bufferLock.unlock() }
        guard let pb = latestPixelBuffer else { return nil }
        return Unmanaged.passRetained(pb)
    }

    // MARK: - FlutterPlugin Method Calls

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "initialize":
            let lensId = args?["lensId"] as? String
            initializeCamera(requestedLensId: lensId, result: result)

        case "dispose":
            removeLifecycleObservers()
            bufferLock.lock()
            latestPixelBuffer = nil
            pendingFrameNotify = false
            bufferLock.unlock()
            audioPool.setRecordingActive(false)
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                if self.session.isRunning {
                    self.session.stopRunning()
                }
                self.videoOutputQueue.async { [weak self] in
                    self?.outputPool = nil
                    self?.outputPoolWidth = 0
                    self?.outputPoolHeight = 0
                }
                DispatchQueue.main.async {
                    self.audioMeterTimer?.invalidate()
                    self.audioMeterTimer = nil
                    self.stateLock.lock()
                    let tid = self.textureId
                    self.textureId = -1
                    self.stateLock.unlock()
                    if tid >= 0 {
                        self.textureRegistry.unregisterTexture(tid)
                    }
                    result(nil)
                }
            }

        case "switchLens":
            guard let lensId = args?["lensId"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "Missing lensId", details: nil))
                return
            }
            switchCamera(lensId: lensId, result: result)

        case "setExposureMode":
            let nextMode = (args?["mode"] as? String) ?? "auto"
            stateLock.lock()
            let prevMode = exposureMode
            exposureMode = nextMode
            if nextMode != prevMode || nextMode == "auto" || nextMode == "manual" {
                baselineExposureProduct = nil
            }
            if let ev = args?["ev"] as? Double { evBias = Float(ev) }
            if let iso = args?["iso"] as? Int { manualIso = Float(iso) }
            if let ns = args?["shutterNs"] as? NSNumber { manualShutterNs = ns.int64Value }
            stateLock.unlock()
            sessionQueue.async { [weak self] in
                self?.applyDeviceControls()
            }
            result(nil)

        case "setWhiteBalance":
            stateLock.lock()
            wbAuto = (args?["auto"] as? Bool) ?? true
            if let k = args?["kelvin"] as? Int { wbKelvin = Float(k) }
            if let t = args?["tint"] as? Double { wbTint = Float(t) }
            stateLock.unlock()
            sessionQueue.async { [weak self] in
                self?.applyDeviceControls()
            }
            result(nil)

        case "setFocus":
            let nextAuto = (args?["auto"] as? Bool) ?? true
            stateLock.lock()
            focusAuto = nextAuto
            if let dist = args?["distanceNormalized"] as? Double {
                manualFocusNormalized = Float(dist)
            }
            stateLock.unlock()
            let tapX = args?["tapX"] as? Double
            let tapY = args?["tapY"] as? Double
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                self.stateLock.lock()
                let isAuto = self.focusAuto
                self.stateLock.unlock()
                if isAuto, let x = tapX, let y = tapY {
                    self.triggerTapFocus(x: x, y: y)
                } else {
                    self.applyDeviceControls()
                }
            }
            result(nil)

        case "setFlashMode":
            stateLock.lock()
            flashMode = (args?["mode"] as? String) ?? "off"
            stateLock.unlock()
            sessionQueue.async { [weak self] in
                self?.applyDeviceControls()
            }
            result(nil)

        case "setZoom":
            if let z = args?["zoom"] as? Double {
                stateLock.lock()
                currentZoom = CGFloat(z)
                stateLock.unlock()
            }
            sessionQueue.async { [weak self] in
                self?.applyDeviceControls()
            }
            result(nil)

        case "capturePhoto":
            let saveDng = (args?["saveDng"] as? Bool) ?? false
            let maxRes = (args?["maxResolution"] as? Bool) ?? true
            let offsets = (args?["bracketEvOffsets"] as? [Double]) ?? [0.0]
            captureStillPhoto(saveDng: saveDng, maxResolution: maxRes, offsets: offsets, result: result)

        case "startVideoRecording":
            let fps = (args?["fps"] as? Int) ?? 30
            let width = (args?["width"] as? Int) ?? 1920
            let recordAudio = (args?["recordAudio"] as? Bool) ?? true
            startVideoRecording(fps: fps, width: width, recordAudio: recordAudio, result: result)

        case "stopVideoRecording":
            stopVideoRecording(result: result)

        case "playSound":
            let cat = (args?["category"] as? String) ?? "dial_tick"
            let respectMute = (args?["respectMute"] as? Bool) ?? true
            let vol = Float((args?["volume"] as? Double) ?? 0.85)
            audioPool.play(category: cat, respectMute: respectMute, volume: vol)
            result(nil)

        case "setVolumeShutterEnabled":
            let enabled = (args?["enabled"] as? Bool) ?? true
            stateLock.lock()
            isVolumeShutterEnabled = enabled
            stateLock.unlock()
            result(nil)

        case "setKeepScreenAwake":
            let enabled = (args?["enabled"] as? Bool) ?? true
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = enabled
            }
            result(nil)

        case "setLiveLook":
            let lutKey = (args?["lutKey"] as? String) ?? "zero"
            let rawLutSize = (args?["lutSize"] as? Int) ?? (args?["lutSize"] as? NSNumber)?.intValue ?? 33
            let lutSize = max(2, rawLutSize)
            let intensity = (args?["intensity"] as? Double) ?? (args?["intensity"] as? NSNumber)?.doubleValue ?? 0.0
            let contrast = (args?["contrast"] as? Double) ?? (args?["contrast"] as? NSNumber)?.doubleValue ?? 1.0
            let saturation = (args?["saturation"] as? Double) ?? (args?["saturation"] as? NSNumber)?.doubleValue ?? 1.0
            let temperature = (args?["temperature"] as? Double) ?? (args?["temperature"] as? NSNumber)?.doubleValue ?? 0.0
            let tint = (args?["tint"] as? Double) ?? (args?["tint"] as? NSNumber)?.doubleValue ?? 0.0
            let vignette = (args?["vignette"] as? Double) ?? (args?["vignette"] as? NSNumber)?.doubleValue ?? 0.0
            let highlights = (args?["highlights"] as? Double) ?? (args?["highlights"] as? NSNumber)?.doubleValue ?? 0.0
            let shadows = (args?["shadows"] as? Double) ?? (args?["shadows"] as? NSNumber)?.doubleValue ?? 0.0

            let expectedBytes = lutSize * lutSize * lutSize * 4 * MemoryLayout<Float>.size
            var uploadedCube: Data?
            if let typed = args?["lutRgba"] as? FlutterStandardTypedData,
               typed.data.count == expectedBytes {
                uploadedCube = typed.data
            }

            lookLock.lock()
            if let cube = uploadedCube {
                lutCubeCache[lutKey] = cube
            }
            activeLook = LiveLookParams(
                lutKey: lutKey,
                lutSize: lutSize,
                intensity: intensity,
                contrast: contrast,
                saturation: saturation,
                temperature: temperature,
                tint: tint,
                vignette: vignette,
                highlights: highlights,
                shadows: shadows
            )
            lookLock.unlock()
            result(true)

        case "setTelemetryEnabled":
            let enabled = (args?["enabled"] as? Bool) ?? false
            stateLock.lock()
            telemetryEnabled = enabled
            stateLock.unlock()
            result(nil)

        case "gradeStillImage":
            handleGradeStillImage(args: args, result: result)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Camera Setup & Lens Discovery

    private func initializeCamera(requestedLensId: String?, result: @escaping FlutterResult) {
        setupLifecycleObservers()
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .denied || auth == .restricted {
            DispatchQueue.main.async {
                result(FlutterError(code: "PERMISSION_DENIED", message: "Camera permission denied", details: nil))
            }
            return
        }
        if auth == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.initializeCamera(requestedLensId: requestedLensId, result: result)
                    } else {
                        result(FlutterError(code: "PERMISSION_DENIED", message: "Camera permission denied", details: nil))
                    }
                }
            }
            return
        }

        let ensureTextureAndStart = { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            let needsRegister = (self.textureId < 0)
            self.stateLock.unlock()
            if needsRegister {
                let newId = self.textureRegistry.register(self)
                self.stateLock.lock()
                if self.textureId < 0 {
                    self.textureId = newId
                } else {
                    self.textureRegistry.unregisterTexture(newId)
                }
                self.stateLock.unlock()
            }

            self.sessionQueue.async { [weak self] in
                guard let self = self else { return }
                self.discoverLenses()
                guard !self.discoveredLenses.isEmpty else {
                    DispatchQueue.main.async {
                        result(FlutterError(code: "NO_CAMERA", message: "No cameras found", details: nil))
                    }
                    return
                }

                if let req = requestedLensId, self.devicesById[req] != nil {
                    self.currentLensId = req
                } else {
                    self.currentLensId = (self.discoveredLenses.first {
                        ($0["facing"] as? String) == "back" && ($0["role"] as? String) == "wide"
                    }?["id"] as? String) ?? (self.discoveredLenses.first?["id"] as? String ?? "")
                }

                self.configureSession(for: self.currentLensId, result: result)
            }
        }

        if Thread.isMainThread {
            ensureTextureAndStart()
        } else {
            DispatchQueue.main.async(execute: ensureTextureAndStart)
        }
    }

    private func discoverLenses() {
        var list: [[String: Any]] = []
        var map: [String: AVCaptureDevice] = [:]

        let types: [AVCaptureDevice.DeviceType] = [
            .builtInUltraWideCamera,
            .builtInWideAngleCamera,
            .builtInTelephotoCamera,
        ]
        let backDiscovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: .back
        )
        for dev in backDiscovery.devices {
            map[dev.uniqueID] = dev
            let (role, label, zoom): (String, String, Double)
            switch dev.deviceType {
            case .builtInUltraWideCamera:
                role = "ultraWide"
                label = "0.5x"
                zoom = 0.5
            case .builtInTelephotoCamera:
                role = "telephoto"
                label = "3x"
                zoom = 3.0
            default:
                role = "wide"
                label = "1x"
                zoom = 1.0
            }
            list.append([
                "id": dev.uniqueID,
                "facing": "back",
                "role": role,
                "label": label,
                "focalLengthMm": 4.2,
                "equiv35mm": role == "ultraWide" ? 13 : (role == "telephoto" ? 77 : 24),
                "zoomFactor": zoom,
                "supportsRaw": true,
                "hasFlash": dev.hasFlash,
                "minFocusDistance": 10.0,
            ])
        }

        let frontDiscovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera],
            mediaType: .video,
            position: .front
        )
        if let front = frontDiscovery.devices.first {
            map[front.uniqueID] = front
            list.append([
                "id": front.uniqueID,
                "facing": "front",
                "role": "front",
                "label": "FRONT",
                "focalLengthMm": 2.7,
                "equiv35mm": 23,
                "zoomFactor": 1.0,
                "supportsRaw": false,
                "hasFlash": false,
                "minFocusDistance": 5.0,
            ])
        }

        devicesById = map
        discoveredLenses = list
    }

    private func switchCamera(lensId: String, result: @escaping FlutterResult) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.currentLensId = lensId
            self.configureSession(for: lensId, result: result)
        }
    }

    private func configureVideoConnection(_ connection: AVCaptureConnection?, mirror: Bool = false) {
        guard let conn = connection else { return }
        if #available(iOS 17.0, *) {
            if conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
        } else {
            if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
        }
        if conn.isVideoMirroringSupported {
            conn.isVideoMirrored = mirror
        }
    }

    private func configureSession(for lensId: String, result: @escaping FlutterResult) {
        guard let device = devicesById[lensId] else {
            DispatchQueue.main.async {
                result(FlutterError(code: "INVALID_LENS", message: "Lens not found", details: nil))
            }
            return
        }

        session.beginConfiguration()
        if session.canSetSessionPreset(.photo) {
            session.sessionPreset = .photo
        }

        if let existingInput = videoInput {
            session.removeInput(existingInput)
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
                videoInput = input
                stateLock.lock()
                videoDevice = device
                baselineExposureProduct = nil
                stateLock.unlock()
            }
        } catch {
            session.commitConfiguration()
            DispatchQueue.main.async {
                result(FlutterError(code: "INPUT_ERROR", message: error.localizedDescription, details: nil))
            }
            return
        }

        if !session.outputs.contains(videoOutput) {
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: videoOutputQueue)
            if session.canAddOutput(videoOutput) {
                session.addOutput(videoOutput)
            }
        }

        if !session.outputs.contains(photoOutput) {
            if session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
                photoOutput.isHighResolutionCaptureEnabled = true
                if #available(iOS 14.3, *) {
                    if photoOutput.isAppleProRAWSupported {
                        photoOutput.isAppleProRAWEnabled = true
                    }
                }
            }
        }

        if !session.outputs.contains(movieOutput) {
            if session.canAddOutput(movieOutput) {
                session.addOutput(movieOutput)
            }
        }

        configureVideoConnection(videoOutput.connection(with: .video), mirror: false)
        configureVideoConnection(photoOutput.connection(with: .video), mirror: false)
        configureVideoConnection(movieOutput.connection(with: .video), mirror: false)

        session.commitConfiguration()
        if !session.isRunning {
            session.startRunning()
        }
        applyDeviceControls()

        let isoMin = Int(device.activeFormat.minISO)
        let isoMax = Int(device.activeFormat.maxISO)
        let expMinNs = Int64(CMTimeGetSeconds(device.activeFormat.minExposureDuration) * 1_000_000_000)
        let expMaxNs = Int64(CMTimeGetSeconds(device.activeFormat.maxExposureDuration) * 1_000_000_000)
        let supportsRaw = !photoOutput.availableRawPhotoPixelFormatTypes.isEmpty

        stateLock.lock()
        let tid = textureId
        stateLock.unlock()

        let payload: [String: Any] = [
            "textureId": tid,
            "previewWidth": 810,
            "previewHeight": 1080,
            "activeLensId": currentLensId,
            "lenses": discoveredLenses,
            "isoMin": isoMin,
            "isoMax": isoMax,
            "exposureMinNs": expMinNs,
            "exposureMaxNs": expMaxNs,
            "minFocusDistance": 10.0,
            "maxZoom": Double(min(device.activeFormat.videoMaxZoomFactor, 12.0)),
            "supportsRaw": supportsRaw,
        ]
        DispatchQueue.main.async {
            result(payload)
        }
    }

    // MARK: - Device Controls

    private func clampedExposureDuration(seconds: Double, for format: AVCaptureDevice.Format) -> CMTime {
        let minDur = format.minExposureDuration
        let maxDur = format.maxExposureDuration
        let minSec = CMTimeGetSeconds(minDur)
        let maxSec = CMTimeGetSeconds(maxDur)
        let clampedSec = min(maxSec, max(minSec, seconds))
        let raw = CMTimeMakeWithSeconds(clampedSec, preferredTimescale: 1_000_000_000)
        return CMTimeMinimum(maxDur, CMTimeMaximum(minDur, raw))
    }

    private func applyDeviceControls() {
        stateLock.lock()
        let device = videoDevice
        let mode = exposureMode
        let ev = evBias
        let targetIso = manualIso
        let targetShutterNs = manualShutterNs
        let existingBaseline = baselineExposureProduct
        let isWbAuto = wbAuto
        let targetKelvin = wbKelvin
        let targetTint = wbTint
        let isFocusAuto = focusAuto
        let targetFocusPos = manualFocusNormalized
        let targetFlashMode = flashMode
        let targetZoom = currentZoom
        stateLock.unlock()

        guard let device = device else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }

            let minIso = device.activeFormat.minISO
            let maxIso = device.activeFormat.maxISO
            let minSec = CMTimeGetSeconds(device.activeFormat.minExposureDuration)
            let maxSec = CMTimeGetSeconds(device.activeFormat.maxExposureDuration)

            switch mode {
            case "auto":
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                let clampedBias = min(device.maxExposureTargetBias, max(device.minExposureTargetBias, ev))
                device.setExposureTargetBias(clampedBias)

            case "manual":
                if device.isExposureModeSupported(.custom) {
                    let iso = min(maxIso, max(minIso, targetIso))
                    let duration = clampedExposureDuration(
                        seconds: Double(targetShutterNs) / 1_000_000_000.0,
                        for: device.activeFormat
                    )
                    device.setExposureModeCustom(duration: duration, iso: iso)
                }

            case "shutterPriority":
                if device.isExposureModeSupported(.custom) {
                    let baseline = existingBaseline ?? max(1e-4, Double(device.iso) * CMTimeGetSeconds(device.exposureDuration))
                    if existingBaseline == nil {
                        stateLock.lock()
                        baselineExposureProduct = baseline
                        stateLock.unlock()
                    }
                    let sec = min(maxSec, max(minSec, Double(targetShutterNs) / 1_000_000_000.0))
                    let currentProduct = baseline * pow(2.0, Double(ev))
                    let computedIso = Float(currentProduct / max(0.00001, sec))
                    let clampedIso = min(maxIso, max(minIso, computedIso))
                    stateLock.lock()
                    manualIso = clampedIso
                    stateLock.unlock()
                    let duration = clampedExposureDuration(seconds: sec, for: device.activeFormat)
                    device.setExposureModeCustom(duration: duration, iso: clampedIso)
                }

            case "isoPriority":
                if device.isExposureModeSupported(.custom) {
                    let baseline = existingBaseline ?? max(1e-4, Double(device.iso) * CMTimeGetSeconds(device.exposureDuration))
                    if existingBaseline == nil {
                        stateLock.lock()
                        baselineExposureProduct = baseline
                        stateLock.unlock()
                    }
                    let iso = min(maxIso, max(minIso, targetIso))
                    let currentProduct = baseline * pow(2.0, Double(ev))
                    let targetSec = currentProduct / Double(max(1.0, iso))
                    let clampedSec = min(maxSec, max(minSec, targetSec))
                    stateLock.lock()
                    manualShutterNs = Int64(clampedSec * 1_000_000_000.0)
                    stateLock.unlock()
                    let duration = clampedExposureDuration(seconds: clampedSec, for: device.activeFormat)
                    device.setExposureModeCustom(duration: duration, iso: iso)
                }

            default:
                break
            }

            // White Balance
            if isWbAuto {
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
            } else if device.isWhiteBalanceModeSupported(.locked) {
                let tempAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                    temperature: min(9500, max(2500, targetKelvin)),
                    tint: min(150, max(-150, targetTint * 100.0))
                )
                var gains = device.deviceWhiteBalanceGains(for: tempAndTint)
                let maxGain = device.maxWhiteBalanceGain
                gains.redGain = min(maxGain, max(1.0, gains.redGain))
                gains.greenGain = min(maxGain, max(1.0, gains.greenGain))
                gains.blueGain = min(maxGain, max(1.0, gains.blueGain))
                device.setWhiteBalanceModeLocked(with: gains)
            }

            // Focus
            if isFocusAuto {
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            } else if device.isLockingFocusWithCustomLensPositionSupported {
                let pos = min(1.0, max(0.0, targetFocusPos))
                device.setFocusModeLocked(lensPosition: pos)
            }

            // Torch (isolated so thermal/availability errors never skip zoom)
            if device.hasTorch {
                if targetFlashMode == "torch" {
                    if device.isTorchAvailable && device.isTorchModeSupported(.on) {
                        do {
                            try device.setTorchModeOn(level: 0.8)
                        } catch {
                            // Ignore transient torch errors
                        }
                    }
                } else if device.isTorchModeSupported(.off) {
                    device.torchMode = .off
                }
            }

            // Zoom
            let maxZoom = min(device.activeFormat.videoMaxZoomFactor, 12.0)
            device.videoZoomFactor = min(maxZoom, max(1.0, targetZoom))
        } catch {
            // Best-effort configuration
        }
    }

    private func triggerTapFocus(x: Double, y: Double) {
        stateLock.lock()
        let device = videoDevice
        let mode = exposureMode
        stateLock.unlock()

        guard let device = device else { return }
        let clampedX = min(1.0, max(0.0, x))
        let clampedY = min(1.0, max(0.0, y))
        let point: CGPoint = device.position == .front
            ? CGPoint(x: clampedY, y: clampedX)
            : CGPoint(x: clampedY, y: 1.0 - clampedX)
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if mode == "auto" && device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.autoExpose) {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
            }
        } catch {
        }
    }

    // MARK: - Live Video Frame + Metal CoreImage LUT Pipeline + Histogram Telemetry

    private func acquireOutputPixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        if outputPool == nil || outputPoolWidth != width || outputPoolHeight != height {
            outputPool = nil
            outputPoolWidth = 0
            outputPoolHeight = 0

            let pixelBufferAttributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            let poolAttributes: [String: Any] = [
                kCVPixelBufferPoolMinimumBufferCountKey as String: 4,
            ]
            var newPool: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(
                kCFAllocatorDefault,
                poolAttributes as CFDictionary,
                pixelBufferAttributes as CFDictionary,
                &newPool
            )
            guard status == kCVReturnSuccess, let createdPool = newPool else {
                return nil
            }
            outputPool = createdPool
            outputPoolWidth = width
            outputPoolHeight = height
        }

        guard let pool = outputPool else { return nil }
        var outBuffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuffer)
        guard status == kCVReturnSuccess else { return nil }
        return outBuffer
    }

    private func applyLookFilters(
        to image: CIImage,
        bounds: CGRect,
        look: LiveLookParams,
        cubeData: Data?,
        vignetteRadius: Double,
        applyHighlightShadow: Bool
    ) -> CIImage {
        var currentImage = image

        let expectedCubeBytes = look.lutSize * look.lutSize * look.lutSize * 4 * MemoryLayout<Float>.size
        if look.lutKey != "zero",
           look.intensity > 0.001,
           look.lutSize >= 2,
           let cube = cubeData,
           cube.count == expectedCubeBytes,
           let cubeFilter = CIFilter(name: "CIColorCubeWithColorSpace") {
            cubeFilter.setValue(currentImage, forKey: kCIInputImageKey)
            cubeFilter.setValue(look.lutSize, forKey: "inputCubeDimension")
            cubeFilter.setValue(cube, forKey: "inputCubeData")
            cubeFilter.setValue(srgbColorSpace, forKey: "inputColorSpace")
            if let lutted = cubeFilter.outputImage?.cropped(to: bounds) {
                if look.intensity < 0.999,
                   let dissolve = CIFilter(name: "CIDissolveTransition") {
                    dissolve.setValue(currentImage, forKey: kCIInputImageKey)
                    dissolve.setValue(lutted, forKey: kCIInputTargetImageKey)
                    dissolve.setValue(look.intensity, forKey: kCIInputTimeKey)
                    if let blended = dissolve.outputImage?.cropped(to: bounds) {
                        currentImage = blended
                    } else {
                        currentImage = lutted
                    }
                } else {
                    currentImage = lutted
                }
            }
        }

        if abs(look.contrast - 1.0) > 0.002 || abs(look.saturation - 1.0) > 0.002,
           let colorControls = CIFilter(name: "CIColorControls") {
            colorControls.setValue(currentImage, forKey: kCIInputImageKey)
            colorControls.setValue(look.contrast, forKey: kCIInputContrastKey)
            colorControls.setValue(look.saturation, forKey: kCIInputSaturationKey)
            if let out = colorControls.outputImage?.cropped(to: bounds) {
                currentImage = out
            }
        }

        if abs(look.temperature) > 0.002 || abs(look.tint) > 0.002,
           let tempTint = CIFilter(name: "CITemperatureAndTint") {
            tempTint.setValue(currentImage, forKey: kCIInputImageKey)
            tempTint.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            tempTint.setValue(
                CIVector(x: 6500 - CGFloat(look.temperature) * 2200, y: CGFloat(look.tint) * 80),
                forKey: "inputTargetNeutral"
            )
            if let out = tempTint.outputImage?.cropped(to: bounds) {
                currentImage = out
            }
        }

        if applyHighlightShadow,
           abs(look.highlights) > 0.002 || abs(look.shadows) > 0.002,
           let hsAdjust = CIFilter(name: "CIHighlightShadowAdjust") {
            let highlightAmount = min(1.0, max(0.2, 1.0 + look.highlights * 0.75))
            let shadowAmount = look.shadows * 0.6
            hsAdjust.setValue(currentImage, forKey: kCIInputImageKey)
            hsAdjust.setValue(highlightAmount, forKey: "inputHighlightAmount")
            hsAdjust.setValue(shadowAmount, forKey: "inputShadowAmount")
            if let out = hsAdjust.outputImage?.cropped(to: bounds) {
                currentImage = out
            }
        }

        if look.vignette > 0.002,
           let vignetteFilter = CIFilter(name: "CIVignette") {
            vignetteFilter.setValue(currentImage, forKey: kCIInputImageKey)
            vignetteFilter.setValue(look.vignette * 1.4, forKey: kCIInputIntensityKey)
            vignetteFilter.setValue(vignetteRadius, forKey: kCIInputRadiusKey)
            if let out = vignetteFilter.outputImage?.cropped(to: bounds) {
                currentImage = out
            }
        }

        return currentImage
    }

    private func handleGradeStillImage(args: [String: Any]?, result: @escaping FlutterResult) {
        guard let sourcePath = args?["sourcePath"] as? String,
              let targetPath = args?["targetPath"] as? String,
              !sourcePath.isEmpty,
              !targetPath.isEmpty else {
            result(nil)
            return
        }

        let lutKey = (args?["lutKey"] as? String) ?? "zero"
        let rawLutSize = (args?["lutSize"] as? Int) ?? (args?["lutSize"] as? NSNumber)?.intValue ?? 33
        let lutSize = max(2, rawLutSize)
        let intensity = (args?["intensity"] as? Double) ?? (args?["intensity"] as? NSNumber)?.doubleValue ?? 0.0
        let contrast = (args?["contrast"] as? Double) ?? (args?["contrast"] as? NSNumber)?.doubleValue ?? 1.0
        let saturation = (args?["saturation"] as? Double) ?? (args?["saturation"] as? NSNumber)?.doubleValue ?? 1.0
        let temperature = (args?["temperature"] as? Double) ?? (args?["temperature"] as? NSNumber)?.doubleValue ?? 0.0
        let tint = (args?["tint"] as? Double) ?? (args?["tint"] as? NSNumber)?.doubleValue ?? 0.0
        let vignette = (args?["vignette"] as? Double) ?? (args?["vignette"] as? NSNumber)?.doubleValue ?? 0.0
        let highlights = (args?["highlights"] as? Double) ?? (args?["highlights"] as? NSNumber)?.doubleValue ?? 0.0
        let shadows = (args?["shadows"] as? Double) ?? (args?["shadows"] as? NSNumber)?.doubleValue ?? 0.0
        let exposure = (args?["exposure"] as? Double) ?? (args?["exposure"] as? NSNumber)?.doubleValue ?? 0.0

        let expectedBytes = lutSize * lutSize * lutSize * 4 * MemoryLayout<Float>.size
        var uploadedCube: Data?
        if let typed = args?["lutRgba"] as? FlutterStandardTypedData,
           typed.data.count == expectedBytes {
            uploadedCube = typed.data
        }

        lookLock.lock()
        if let cube = uploadedCube {
            lutCubeCache[lutKey] = cube
        }
        let cubeData = uploadedCube ?? lutCubeCache[lutKey]
        lookLock.unlock()

        if lutKey != "zero" && intensity > 0.001 {
            guard let cube = cubeData, cube.count == expectedBytes else {
                result(nil)
                return
            }
        }

        let look = LiveLookParams(
            lutKey: lutKey,
            lutSize: lutSize,
            intensity: intensity,
            contrast: contrast,
            saturation: saturation,
            temperature: temperature,
            tint: tint,
            vignette: vignette,
            highlights: highlights,
            shadows: shadows
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else {
                DispatchQueue.main.async { result(nil) }
                return
            }

            let sourceUrl = URL(fileURLWithPath: sourcePath)
            let targetUrl = URL(fileURLWithPath: targetPath)
            guard let baseImage = CIImage(contentsOf: sourceUrl, options: [.applyOrientationProperty: true]),
                  !baseImage.extent.isEmpty else {
                DispatchQueue.main.async { result(nil) }
                return
            }

            let baseExtent = baseImage.extent
            var currentImage = baseImage

            if abs(exposure) > 0.002,
               let exposureFilter = CIFilter(name: "CIExposureAdjust") {
                exposureFilter.setValue(currentImage, forKey: kCIInputImageKey)
                exposureFilter.setValue(exposure, forKey: kCIInputEVKey)
                if let out = exposureFilter.outputImage?.cropped(to: baseExtent) {
                    currentImage = out
                }
            }

            currentImage = self.applyLookFilters(
                to: currentImage,
                bounds: baseExtent,
                look: look,
                cubeData: cubeData,
                vignetteRadius: 2.0,
                applyHighlightShadow: true
            ).cropped(to: baseExtent)

            guard !currentImage.extent.isEmpty else {
                DispatchQueue.main.async { result(nil) }
                return
            }

            do {
                try FileManager.default.createDirectory(
                    at: targetUrl.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try self.ciContext.writeJPEGRepresentation(
                    of: currentImage,
                    to: targetUrl,
                    colorSpace: self.srgbColorSpace,
                    options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.92]
                )
                let width = Int(baseExtent.width.rounded())
                let height = Int(baseExtent.height.rounded())
                DispatchQueue.main.async {
                    result([
                        "width": width,
                        "height": height,
                    ])
                }
            } catch {
                DispatchQueue.main.async {
                    result(nil)
                }
            }
        }
    }

    private func renderLiveLookIfPossible(_ pb: CVPixelBuffer) -> CVPixelBuffer {
        let inW = CVPixelBufferGetWidth(pb)
        let inH = CVPixelBufferGetHeight(pb)
        guard inW > 0, inH > 0 else { return pb }

        let maxLongEdge = 1080.0
        let longEdge = Double(max(inW, inH))
        let scale = longEdge > maxLongEdge ? (maxLongEdge / longEdge) : 1.0
        let outW = min(1080, max(2, Int((Double(inW) * scale / 2.0).rounded()) * 2))
        let outH = min(1080, max(2, Int((Double(inH) * scale / 2.0).rounded()) * 2))

        guard let outPb = acquireOutputPixelBuffer(width: outW, height: outH) else {
            return pb
        }

        let targetRect = CGRect(x: 0, y: 0, width: outW, height: outH)
        let scaleX = CGFloat(outW) / CGFloat(inW)
        let scaleY = CGFloat(outH) / CGFloat(inH)
        let scaledImage = CIImage(cvPixelBuffer: pb)
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .cropped(to: targetRect)

        lookLock.lock()
        let look = activeLook
        let cubeData = lutCubeCache[look.lutKey]
        lookLock.unlock()

        let currentImage = applyLookFilters(
            to: scaledImage,
            bounds: targetRect,
            look: look,
            cubeData: cubeData,
            vignetteRadius: 1.5,
            applyHighlightShadow: false
        )

        guard !currentImage.extent.isEmpty else {
            return pb
        }

        ciContext.render(currentImage, to: outPb, bounds: targetRect, colorSpace: srgbColorSpace)
        return outPb
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let finalBuffer = renderLiveLookIfPossible(pb)

        stateLock.lock()
        let tid = textureId
        let shouldEmitTelemetry = telemetryEnabled
        stateLock.unlock()

        bufferLock.lock()
        latestPixelBuffer = finalBuffer
        let shouldScheduleNotify = (tid >= 0) && !pendingFrameNotify
        if shouldScheduleNotify {
            pendingFrameNotify = true
        }
        bufferLock.unlock()

        if shouldScheduleNotify {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.bufferLock.lock()
                self.pendingFrameNotify = false
                self.bufferLock.unlock()

                self.stateLock.lock()
                let currentTid = self.textureId
                self.stateLock.unlock()
                if currentTid >= 0 {
                    self.textureRegistry.textureFrameAvailable(currentTid)
                }
            }
        }

        frameCounter += 1
        if shouldEmitTelemetry && frameCounter % 10 == 0 {
            analyzeHistogramAndEmit(finalBuffer)
        }
    }

    private func analyzeHistogramAndEmit(_ pb: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let width = CVPixelBufferGetWidth(pb)
        let height = CVPixelBufferGetHeight(pb)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        var lumaBins = [Int](repeating: 0, count: 32)
        var rBins = [Int](repeating: 0, count: 32)
        var gBins = [Int](repeating: 0, count: 32)
        var bBins = [Int](repeating: 0, count: 32)
        var samples = 0
        var lumaSum = 0.0
        var hiClip = 0
        var loClip = 0

        let step = max(8, width / 40)
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let offset = y * bytesPerRow + x * 4
                let b = Int(ptr[offset])
                let g = Int(ptr[offset + 1])
                let r = Int(ptr[offset + 2])
                let luma = (r * 54 + g * 183 + b * 19) >> 8

                lumaBins[(luma * 31) / 255] += 1
                rBins[(r * 31) / 255] += 1
                gBins[(g * 31) / 255] += 1
                bBins[(b * 31) / 255] += 1

                if luma >= 247 { hiClip += 1 }
                if luma <= 8 { loClip += 1 }
                lumaSum += Double(luma) / 255.0
                samples += 1
                x += step
            }
            y += step
        }

        guard samples > 0 else { return }
        lastSceneLuma = lumaSum / Double(samples)

        func normalize(_ bins: [Int]) -> [Double] {
            let m = max(1, bins.max() ?? 1)
            return bins.map { Double($0) / Double(m) }
        }

        stateLock.lock()
        let dev = videoDevice
        let fallbackFocus = manualFocusNormalized
        stateLock.unlock()
        let iso = Int(dev?.iso ?? 100)
        let shutterNs = Int64(CMTimeGetSeconds(dev?.exposureDuration ?? CMTime(value: 1, timescale: 60)) * 1_000_000_000)
        let focusDist = Double(dev?.lensPosition ?? fallbackFocus)

        let payload: [String: Any] = [
            "type": "telemetry",
            "luma": normalize(lumaBins),
            "r": normalize(rBins),
            "g": normalize(gBins),
            "b": normalize(bBins),
            "iso": iso,
            "shutterNs": shutterNs,
            "focusDistance": focusDist,
            "highlightClipPct": Double(hiClip) / Double(samples),
            "shadowClipPct": Double(loClip) / Double(samples),
        ]
        DispatchQueue.main.async { [weak self] in
            self?.eventSink?(payload)
        }
    }

    // MARK: - Still Capture & Bracketing

    private func selectRawPixelFormat(
        saveDng: Bool,
        isBracket: Bool,
        device: AVCaptureDevice?
    ) -> OSType? {
        let rawTypes = photoOutput.availableRawPhotoPixelFormatTypes
        guard saveDng, !rawTypes.isEmpty else { return nil }

        // Apple ProRAW is preferred for single-shot DNG (not supported in bracketed settings).
        if !isBracket, let proRaw = rawTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) {
            return proRaw
        }

        // Bayer RAW requires videoZoomFactor == 1.0 (and photoQualityPrioritization = .speed).
        let zoom = device?.videoZoomFactor ?? 1.0
        guard abs(zoom - 1.0) < 0.001 else {
            return nil
        }
        return rawTypes.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
    }

    private func captureStillPhoto(
        saveDng: Bool,
        maxResolution: Bool,
        offsets: [Double],
        result: @escaping FlutterResult
    ) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.pendingPhotoResult == nil else {
                DispatchQueue.main.async {
                    result(FlutterError(code: "BUSY", message: "Capture in progress", details: nil))
                }
                return
            }

            self.stateLock.lock()
            let device = self.videoDevice
            let currentFlash = self.flashMode
            self.stateLock.unlock()

            let maxBracket = Int(self.photoOutput.maxBracketedCapturePhotoCount)
            let isBracket = offsets.count > 1 && maxBracket >= 2
            let effectiveOffsets: [Double] = isBracket ? Array(offsets.prefix(maxBracket)) : [offsets.first ?? 0.0]

            let selectedRawFmt = self.selectRawPixelFormat(
                saveDng: saveDng,
                isBracket: isBracket,
                device: device
            )

            self.pendingPhotoResult = result
            self.capturedPhotoPaths = []
            self.capturedRawPaths = []
            self.expectedPhotoCount = effectiveOffsets.count
            self.receivedProcessedCount = 0
            self.receivedRawCount = 0
            self.expectRawCapture = (selectedRawFmt != nil)

            let avFlash: AVCaptureDevice.FlashMode
            switch currentFlash {
            case "on": avFlash = .on
            case "auto": avFlash = .auto
            default: avFlash = .off
            }

            if isBracket {
                let minBias = device?.minExposureTargetBias ?? -2.0
                let maxBias = device?.maxExposureTargetBias ?? 2.0
                let bracketed = effectiveOffsets.map { offset in
                    let clampedBias = min(maxBias, max(minBias, Float(offset)))
                    return AVCaptureAutoExposureBracketedStillImageSettings.autoExposureSettings(
                        exposureTargetBias: clampedBias
                    )
                }
                let settings = AVCapturePhotoBracketSettings(
                    rawPixelFormatType: selectedRawFmt ?? 0,
                    processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg],
                    bracketedSettings: bracketed
                )
                settings.isHighResolutionPhotoEnabled = maxResolution
                if let rawFmt = selectedRawFmt, AVCapturePhotoOutput.isBayerRAWPixelFormat(rawFmt) {
                    settings.photoQualityPrioritization = .speed
                }
                if #available(iOS 18.0, *), self.photoOutput.isShutterSoundSuppressionSupported {
                    settings.isShutterSoundSuppressionEnabled = true
                }
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            } else {
                let settings: AVCapturePhotoSettings
                if let rawFmt = selectedRawFmt {
                    settings = AVCapturePhotoSettings(
                        rawPixelFormatType: rawFmt,
                        processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg]
                    )
                    if AVCapturePhotoOutput.isBayerRAWPixelFormat(rawFmt) {
                        settings.photoQualityPrioritization = .speed
                    }
                } else {
                    settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                }
                settings.isHighResolutionPhotoEnabled = maxResolution
                if self.photoOutput.supportedFlashModes.contains(avFlash) {
                    settings.flashMode = avFlash
                }
                if #available(iOS 18.0, *), self.photoOutput.isShutterSoundSuppressionSupported {
                    settings.isShutterSoundSuppressionEnabled = true
                }
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let isRaw = photo.isRawPhoto
        let photoData = (error == nil) ? photo.fileDataRepresentation() : nil

        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.pendingPhotoResult != nil else { return }

            if let err = error {
                let res = self.pendingPhotoResult
                self.pendingPhotoResult = nil
                DispatchQueue.main.async {
                    res?(FlutterError(code: "CAPTURE_FAILED", message: err.localizedDescription, details: nil))
                }
                return
            }

            let tempDir = FileManager.default.temporaryDirectory
            let ts = Int64(Date().timeIntervalSince1970 * 1000)

            if isRaw {
                let idx = self.receivedRawCount
                self.receivedRawCount += 1
                if let data = photoData {
                    let rawUrl = tempDir.appendingPathComponent("kinetik_raw_\(ts)_\(idx).dng")
                    do {
                        try data.write(to: rawUrl)
                        self.capturedRawPaths.append(rawUrl.path)
                    } catch {
                        // Omit failed DNG path
                    }
                }
            } else {
                let idx = self.receivedProcessedCount
                self.receivedProcessedCount += 1
                if let data = photoData {
                    let jpgUrl = tempDir.appendingPathComponent("kinetik_\(ts)_\(idx).jpg")
                    do {
                        try data.write(to: jpgUrl)
                        self.capturedPhotoPaths.append(jpgUrl.path)
                    } catch {
                        // Omit failed JPEG path
                    }
                }
            }

            let processedDone = self.receivedProcessedCount >= self.expectedPhotoCount
            let rawDone = !self.expectRawCapture || self.receivedRawCount >= self.expectedPhotoCount
            if processedDone && rawDone, let res = self.pendingPhotoResult {
                self.pendingPhotoResult = nil
                if self.capturedPhotoPaths.isEmpty {
                    DispatchQueue.main.async {
                        res(FlutterError(code: "CAPTURE_FAILED", message: "No photo data captured", details: nil))
                    }
                    return
                }

                self.stateLock.lock()
                let dev = self.videoDevice
                let kelvin = Int(self.wbKelvin)
                self.stateLock.unlock()

                let payload: [String: Any] = [
                    "paths": self.capturedPhotoPaths,
                    "rawPaths": self.capturedRawPaths,
                    "metadata": [
                        "iso": Int(dev?.iso ?? 100),
                        "shutterNs": Int64(CMTimeGetSeconds(dev?.exposureDuration ?? CMTime(value: 1, timescale: 60)) * 1_000_000_000),
                        "kelvin": kelvin,
                        "focalLengthMm": 4.2,
                        "aperture": Double(dev?.lensAperture ?? 1.8),
                    ],
                ]
                DispatchQueue.main.async {
                    res(payload)
                }
            }
        }
    }

    // MARK: - Pro Video Recording

    private func startVideoRecording(
        fps: Int,
        width: Int,
        recordAudio: Bool,
        result: @escaping FlutterResult
    ) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard !self.movieOutput.isRecording,
                  self.pendingVideoStartResult == nil,
                  self.videoFinishResult == nil else {
                DispatchQueue.main.async {
                    result(FlutterError(code: "ALREADY_RECORDING", message: "Already recording", details: nil))
                }
                return
            }

            self.audioPool.setRecordingActive(true)

            self.session.beginConfiguration()
            let targetPreset: AVCaptureSession.Preset = width >= 3840 ? .hd4K3840x2160 : .hd1920x1080
            if self.session.canSetSessionPreset(targetPreset) {
                self.session.sessionPreset = targetPreset
            } else if targetPreset != .hd1920x1080 && self.session.canSetSessionPreset(.hd1920x1080) {
                self.session.sessionPreset = .hd1920x1080
            } else if self.session.canSetSessionPreset(.high) {
                self.session.sessionPreset = .high
            }

            if recordAudio {
                if self.audioInput == nil,
                   let mic = AVCaptureDevice.default(for: .audio),
                   let micInput = try? AVCaptureDeviceInput(device: mic),
                   self.session.canAddInput(micInput) {
                    self.session.addInput(micInput)
                    self.audioInput = micInput
                }
            } else if let existingAudio = self.audioInput {
                self.session.removeInput(existingAudio)
                self.audioInput = nil
            }

            self.configureVideoConnection(self.movieOutput.connection(with: .video), mirror: false)
            self.configureVideoConnection(self.videoOutput.connection(with: .video), mirror: false)
            self.session.commitConfiguration()

            self.stateLock.lock()
            let dev = self.videoDevice
            self.stateLock.unlock()

            if let dev = dev {
                let requestedFps = Double(max(1, fps))
                let supportsCurrent = dev.activeFormat.videoSupportedFrameRateRanges.contains {
                    requestedFps >= $0.minFrameRate && requestedFps <= $0.maxFrameRate
                }
                if !supportsCurrent {
                    let currentDims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
                    let matchingFormat = dev.formats.first(where: { fmt in
                        let dims = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
                        let fpsOk = fmt.videoSupportedFrameRateRanges.contains {
                            requestedFps >= $0.minFrameRate && requestedFps <= $0.maxFrameRate
                        }
                        return fpsOk && dims.width == currentDims.width && dims.height == currentDims.height
                    }) ?? dev.formats.first(where: { fmt in
                        fmt.videoSupportedFrameRateRanges.contains {
                            requestedFps >= $0.minFrameRate && requestedFps <= $0.maxFrameRate
                        }
                    })

                    if let fmt = matchingFormat {
                        self.session.beginConfiguration()
                        if self.session.canSetSessionPreset(.inputPriority) {
                            self.session.sessionPreset = .inputPriority
                        }
                        do {
                            try dev.lockForConfiguration()
                            defer { dev.unlockForConfiguration() }
                            dev.activeFormat = fmt
                        } catch {
                            // Ignore format switch error; clamp against activeFormat below
                        }
                        self.configureVideoConnection(self.movieOutput.connection(with: .video), mirror: false)
                        self.configureVideoConnection(self.videoOutput.connection(with: .video), mirror: false)
                        self.session.commitConfiguration()
                    }
                }

                do {
                    try dev.lockForConfiguration()
                    defer { dev.unlockForConfiguration() }
                    let ranges = dev.activeFormat.videoSupportedFrameRateRanges
                    if let targetRange = ranges.first(where: {
                        requestedFps >= $0.minFrameRate && requestedFps <= $0.maxFrameRate
                    }) ?? ranges.max(by: { $0.maxFrameRate < $1.maxFrameRate }) {
                        let clampedFps = min(targetRange.maxFrameRate, max(targetRange.minFrameRate, requestedFps))
                        let desired = CMTime(value: 1, timescale: CMTimeScale(max(1, Int(clampedFps.rounded()))))
                        let clampedDur = CMTimeMinimum(
                            targetRange.maxFrameDuration,
                            CMTimeMaximum(targetRange.minFrameDuration, desired)
                        )
                        dev.activeVideoMinFrameDuration = clampedDur
                        dev.activeVideoMaxFrameDuration = clampedDur
                    }
                } catch {
                    // Best-effort FPS configuration; lockForConfiguration failed so do not unlock
                }
            }

            let outUrl = FileManager.default.temporaryDirectory
                .appendingPathComponent("kinetik_vid_\(Int64(Date().timeIntervalSince1970 * 1000)).mov")
            try? FileManager.default.removeItem(at: outUrl)

            self.stateLock.lock()
            self.videoStartDate = Date()
            self.isRecordingAudio = recordAudio && (self.audioInput != nil)
            self.stateLock.unlock()

            self.pendingVideoStartResult = result
            self.movieOutput.startRecording(to: outUrl, recordingDelegate: self)
        }
    }

    private func stopVideoRecording(result: @escaping FlutterResult) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.movieOutput.isRecording else {
                DispatchQueue.main.async {
                    result(FlutterError(code: "NOT_RECORDING", message: "Not recording", details: nil))
                }
                return
            }
            guard self.videoFinishResult == nil else {
                DispatchQueue.main.async {
                    result(FlutterError(code: "BUSY", message: "Stop recording already in progress", details: nil))
                }
                return
            }
            self.videoFinishResult = result
            self.movieOutput.stopRecording()
        }
    }

    func fileOutput(
        _ output: AVCaptureFileOutput,
        didStartRecordingTo fileURL: URL,
        from connections: [AVCaptureConnection]
    ) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            self.videoStartDate = Date()
            self.stateLock.unlock()

            let startRes = self.pendingVideoStartResult
            self.pendingVideoStartResult = nil

            DispatchQueue.main.async {
                self.audioMeterTimer?.invalidate()
                self.audioMeterTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                    guard let self = self else { return }
                    self.stateLock.lock()
                    let start = self.videoStartDate
                    let audioEnabled = self.isRecordingAudio
                    self.stateLock.unlock()
                    guard let start = start else { return }

                    let elapsedMs = Int64(Date().timeIntervalSince(start) * 1000)
                    let level: Double
                    if audioEnabled,
                       let db = self.movieOutput.connection(with: .audio)?.audioChannels.first?.averagePowerLevel,
                       db.isFinite {
                        level = max(0.0, min(1.0, Double((db + 60.0) / 60.0)))
                    } else {
                        level = 0.0
                    }
                    self.eventSink?([
                        "type": "audioPeak",
                        "level": level,
                        "durationMs": elapsedMs,
                    ])
                }
                startRes?(nil)
            }
        }
    }

    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.audioMeterTimer?.invalidate()
            self?.audioMeterTimer = nil
        }

        stateLock.lock()
        let start = videoStartDate
        videoStartDate = nil
        isRecordingAudio = false
        let dev = videoDevice
        stateLock.unlock()
        let durationMs = Int64((Date().timeIntervalSince(start ?? Date())) * 1000)

        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.session.beginConfiguration()
            if let dev = dev {
                do {
                    try dev.lockForConfiguration()
                    defer { dev.unlockForConfiguration() }
                    dev.activeVideoMinFrameDuration = .invalid
                    dev.activeVideoMaxFrameDuration = .invalid
                } catch {
                    // Best-effort reset
                }
            }
            if self.session.canSetSessionPreset(.photo) {
                self.session.sessionPreset = .photo
            }
            self.configureVideoConnection(self.videoOutput.connection(with: .video), mirror: false)
            self.configureVideoConnection(self.photoOutput.connection(with: .video), mirror: false)
            self.configureVideoConnection(self.movieOutput.connection(with: .video), mirror: false)
            self.session.commitConfiguration()
            self.applyDeviceControls()

            self.audioPool.setRecordingActive(false)

            let startRes = self.pendingVideoStartResult
            self.pendingVideoStartResult = nil
            let finishRes = self.videoFinishResult
            self.videoFinishResult = nil

            DispatchQueue.main.async {
                if let err = error {
                    let flutterErr = FlutterError(code: "VIDEO_ERROR", message: err.localizedDescription, details: nil)
                    startRes?(flutterErr)
                    finishRes?(flutterErr)
                } else {
                    startRes?(nil)
                    finishRes?([
                        "path": outputFileURL.path,
                        "durationMs": durationMs,
                    ])
                }
            }
        }
    }
}
