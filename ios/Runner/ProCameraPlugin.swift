import AVFoundation
import CoreMedia
import CoreVideo
import Flutter
import Foundation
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
    private let bufferLock = NSLock()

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

    // Telemetry state
    private var frameCounter: Int = 0
    private var lastSceneLuma: Double = 0.45

    // Capture callbacks
    private var pendingPhotoResult: FlutterResult?
    private var capturedPhotoPaths: [String] = []
    private var capturedRawPaths: [String] = []
    private var expectedPhotoCount: Int = 1
    private var receivedProcessedCount: Int = 0
    private var receivedRawCount: Int = 0
    private var expectRawCapture: Bool = false

    // Video recording
    private var videoStartDate: Date?
    private var videoFinishResult: FlutterResult?
    private var audioMeterTimer: Timer?

    // Volume shutter observer
    private var isVolumeShutterEnabled: Bool = true
    private var volumeObserver: NSKeyValueObservation?
    private var lastVolume: Float = AVAudioSession.sharedInstance().outputVolume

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
    }

    deinit {
        volumeObserver?.invalidate()
        audioMeterTimer?.invalidate()
    }

    private func setupVolumeObserver() {
        let session = AVAudioSession.sharedInstance()
        lastVolume = session.outputVolume
        volumeObserver = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let self = self, self.isVolumeShutterEnabled else { return }
            if let newVal = change.newValue, abs(newVal - self.lastVolume) > 0.001 {
                self.lastVolume = newVal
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
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                if self.session.isRunning {
                    self.session.stopRunning()
                }
                DispatchQueue.main.async { result(nil) }
            }

        case "switchLens":
            guard let lensId = args?["lensId"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "Missing lensId", details: nil))
                return
            }
            switchCamera(lensId: lensId, result: result)

        case "setExposureMode":
            exposureMode = (args?["mode"] as? String) ?? "auto"
            if let ev = args?["ev"] as? Double { evBias = Float(ev) }
            if let iso = args?["iso"] as? Int { manualIso = Float(iso) }
            if let ns = args?["shutterNs"] as? NSNumber { manualShutterNs = ns.int64Value }
            sessionQueue.async { [weak self] in
                self?.applyDeviceControls()
            }
            result(nil)

        case "setWhiteBalance":
            wbAuto = (args?["auto"] as? Bool) ?? true
            if let k = args?["kelvin"] as? Int { wbKelvin = Float(k) }
            if let t = args?["tint"] as? Double { wbTint = Float(t) }
            sessionQueue.async { [weak self] in
                self?.applyDeviceControls()
            }
            result(nil)

        case "setFocus":
            focusAuto = (args?["auto"] as? Bool) ?? true
            if let dist = args?["distanceNormalized"] as? Double {
                manualFocusNormalized = Float(dist)
            }
            let tapX = args?["tapX"] as? Double
            let tapY = args?["tapY"] as? Double
            sessionQueue.async { [weak self] in
                if let self = self {
                    if self.focusAuto, let x = tapX, let y = tapY {
                        self.triggerTapFocus(x: x, y: y)
                    } else {
                        self.applyDeviceControls()
                    }
                }
            }
            result(nil)

        case "setFlashMode":
            flashMode = (args?["mode"] as? String) ?? "off"
            sessionQueue.async { [weak self] in
                self?.applyDeviceControls()
            }
            result(nil)

        case "setZoom":
            if let z = args?["zoom"] as? Double {
                currentZoom = CGFloat(z)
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
            isVolumeShutterEnabled = (args?["enabled"] as? Bool) ?? true
            result(nil)

        case "setKeepScreenAwake":
            let enabled = (args?["enabled"] as? Bool) ?? true
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = enabled
            }
            result(nil)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Camera Setup & Lens Discovery

    private func initializeCamera(requestedLensId: String?, result: @escaping FlutterResult) {
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .denied || auth == .restricted {
            result(FlutterError(code: "PERMISSION_DENIED", message: "Camera permission denied", details: nil))
            return
        }
        if auth == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    self?.initializeCamera(requestedLensId: requestedLensId, result: result)
                } else {
                    DispatchQueue.main.async {
                        result(FlutterError(code: "PERMISSION_DENIED", message: "Camera permission denied", details: nil))
                    }
                }
            }
            return
        }

        if textureId < 0 {
            textureId = textureRegistry.register(self)
        }

        sessionQueue.async { [weak self] in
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

    private func configureSession(for lensId: String, result: @escaping FlutterResult) {
        guard let device = devicesById[lensId] else {
            DispatchQueue.main.async {
                result(FlutterError(code: "INVALID_LENS", message: "Lens not found", details: nil))
            }
            return
        }

        session.beginConfiguration()
        session.sessionPreset = .photo

        if let existingInput = videoInput {
            session.removeInput(existingInput)
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
                videoInput = input
                videoDevice = device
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

        if let conn = videoOutput.connection(with: .video) {
            if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
            if conn.isVideoMirroringSupported {
                conn.isVideoMirrored = (device.position == .front)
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

        let payload: [String: Any] = [
            "textureId": textureId,
            "previewWidth": 1080,
            "previewHeight": 1440,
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

    private func applyDeviceControls() {
        guard let device = videoDevice else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }

            let minIso = device.activeFormat.minISO
            let maxIso = device.activeFormat.maxISO
            let minSec = CMTimeGetSeconds(device.activeFormat.minExposureDuration)
            let maxSec = CMTimeGetSeconds(device.activeFormat.maxExposureDuration)

            switch exposureMode {
            case "auto":
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                let clampedBias = min(device.maxExposureTargetBias, max(device.minExposureTargetBias, evBias))
                device.setExposureTargetBias(clampedBias)

            case "manual":
                let iso = min(maxIso, max(minIso, manualIso))
                let sec = min(maxSec, max(minSec, Double(manualShutterNs) / 1_000_000_000.0))
                let duration = CMTimeMakeWithSeconds(sec, preferredTimescale: 1_000_000_000)
                device.setExposureModeCustom(duration: duration, iso: iso)

            case "shutterPriority":
                let sec = min(maxSec, max(minSec, Double(manualShutterNs) / 1_000_000_000.0))
                let currentProduct = Double(device.iso) * CMTimeGetSeconds(device.exposureDuration) * pow(2.0, Double(evBias))
                let targetIso = Float(currentProduct / max(0.00001, sec))
                let clampedIso = min(maxIso, max(minIso, targetIso))
                manualIso = clampedIso
                let duration = CMTimeMakeWithSeconds(sec, preferredTimescale: 1_000_000_000)
                device.setExposureModeCustom(duration: duration, iso: clampedIso)

            case "isoPriority":
                let iso = min(maxIso, max(minIso, manualIso))
                let currentProduct = Double(device.iso) * CMTimeGetSeconds(device.exposureDuration) * pow(2.0, Double(evBias))
                let targetSec = currentProduct / Double(max(1.0, iso))
                let clampedSec = min(maxSec, max(minSec, targetSec))
                manualShutterNs = Int64(clampedSec * 1_000_000_000.0)
                let duration = CMTimeMakeWithSeconds(clampedSec, preferredTimescale: 1_000_000_000)
                device.setExposureModeCustom(duration: duration, iso: iso)

            default:
                break
            }

            // White Balance
            if wbAuto {
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
            } else {
                let tempAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                    temperature: min(9500, max(2500, wbKelvin)),
                    tint: min(150, max(-150, wbTint * 100.0))
                )
                var gains = device.deviceWhiteBalanceGains(for: tempAndTint)
                let maxGain = device.maxWhiteBalanceGain
                gains.redGain = min(maxGain, max(1.0, gains.redGain))
                gains.greenGain = min(maxGain, max(1.0, gains.greenGain))
                gains.blueGain = min(maxGain, max(1.0, gains.blueGain))
                device.setWhiteBalanceModeLocked(with: gains)
            }

            // Focus
            if focusAuto {
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            } else if device.isLockingFocusWithCustomLensPositionSupported {
                let pos = min(1.0, max(0.0, manualFocusNormalized))
                device.setFocusModeLocked(lensPosition: pos)
            }

            // Torch
            if device.hasTorch {
                if flashMode == "torch" {
                    try device.setTorchModeOn(level: 0.8)
                } else {
                    device.torchMode = .off
                }
            }

            // Zoom
            let maxZoom = min(device.activeFormat.videoMaxZoomFactor, 12.0)
            device.videoZoomFactor = min(maxZoom, max(1.0, currentZoom))
        } catch {
            // Best-effort configuration
        }
    }

    private func triggerTapFocus(x: Double, y: Double) {
        guard let device = videoDevice else { return }
        let point = CGPoint(x: min(1.0, max(0.0, x)), y: min(1.0, max(0.0, y)))
        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if exposureMode == "auto" && device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch {
        }
    }

    // MARK: - Live Video Frame + Histogram Telemetry

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        bufferLock.lock()
        latestPixelBuffer = pb
        bufferLock.unlock()

        if textureId >= 0 {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.textureId >= 0 else { return }
                self.textureRegistry.textureFrameAvailable(self.textureId)
            }
        }

        frameCounter += 1
        if frameCounter % 4 == 0 {
            analyzeHistogramAndEmit(pb)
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

        let dev = videoDevice
        let iso = Int(dev?.iso ?? 100)
        let shutterNs = Int64(CMTimeGetSeconds(dev?.exposureDuration ?? CMTime(value: 1, timescale: 60)) * 1_000_000_000)
        let focusDist = Double(dev?.lensPosition ?? manualFocusNormalized)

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

            self.pendingPhotoResult = result
            self.capturedPhotoPaths = []
            self.capturedRawPaths = []
            self.expectedPhotoCount = max(1, offsets.count)
            self.receivedProcessedCount = 0
            self.receivedRawCount = 0

            let rawTypes = self.photoOutput.availableRawPhotoPixelFormatTypes
            self.expectRawCapture = saveDng && !rawTypes.isEmpty

            let avFlash: AVCaptureDevice.FlashMode
            switch self.flashMode {
            case "on": avFlash = .on
            case "auto": avFlash = .auto
            default: avFlash = .off
            }

            if offsets.count > 1 {
                let bracketed = offsets.map {
                    AVCaptureAutoExposureBracketedStillImageSettings.autoExposureSettings(exposureTargetBias: Float($0))
                }
                let settings = AVCapturePhotoBracketSettings(
                    rawPixelFormatType: self.expectRawCapture ? rawTypes.first! : 0,
                    processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg],
                    bracketedSettings: bracketed
                )
                settings.isHighResolutionPhotoEnabled = maxResolution
                if self.photoOutput.supportedFlashModes.contains(avFlash) {
                    settings.flashMode = avFlash
                }
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            } else {
                let settings: AVCapturePhotoSettings
                if self.expectRawCapture, let rawFmt = rawTypes.first {
                    settings = AVCapturePhotoSettings(
                        rawPixelFormatType: rawFmt,
                        processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg]
                    )
                } else {
                    settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                }
                settings.isHighResolutionPhotoEnabled = maxResolution
                if self.photoOutput.supportedFlashModes.contains(avFlash) {
                    settings.flashMode = avFlash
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
        if let err = error {
            DispatchQueue.main.async { [weak self] in
                self?.pendingPhotoResult?(
                    FlutterError(code: "CAPTURE_FAILED", message: err.localizedDescription, details: nil)
                )
                self?.pendingPhotoResult = nil
            }
            return
        }

        guard let data = photo.fileDataRepresentation() else { return }
        let tempDir = FileManager.default.temporaryDirectory
        let ts = Int64(Date().timeIntervalSince1970 * 1000)

        if photo.isRawPhoto {
            let rawUrl = tempDir.appendingPathComponent("kinetik_raw_\(ts)_\(receivedRawCount).dng")
            try? data.write(to: rawUrl)
            capturedRawPaths.append(rawUrl.path)
            receivedRawCount += 1
        } else {
            let jpgUrl = tempDir.appendingPathComponent("kinetik_\(ts)_\(receivedProcessedCount).jpg")
            try? data.write(to: jpgUrl)
            capturedPhotoPaths.append(jpgUrl.path)
            receivedProcessedCount += 1
        }

        let processedDone = receivedProcessedCount >= expectedPhotoCount
        let rawDone = !expectRawCapture || receivedRawCount >= expectedPhotoCount
        if processedDone && rawDone, let res = pendingPhotoResult {
            pendingPhotoResult = nil
            let dev = videoDevice
            let payload: [String: Any] = [
                "paths": capturedPhotoPaths,
                "rawPaths": capturedRawPaths,
                "metadata": [
                    "iso": Int(dev?.iso ?? 100),
                    "shutterNs": Int64(CMTimeGetSeconds(dev?.exposureDuration ?? CMTime(value: 1, timescale: 60)) * 1_000_000_000),
                    "kelvin": Int(wbKelvin),
                    "focalLengthMm": 4.2,
                    "aperture": Double(dev?.lensAperture ?? 1.8),
                ],
            ]
            DispatchQueue.main.async {
                res(payload)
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
            guard !self.movieOutput.isRecording else {
                DispatchQueue.main.async {
                    result(FlutterError(code: "ALREADY_RECORDING", message: "Already recording", details: nil))
                }
                return
            }

            self.session.beginConfiguration()
            self.session.sessionPreset = width >= 3840 ? .hd4K3840x2160 : .hd1920x1080
            if recordAudio, self.audioInput == nil,
               let mic = AVCaptureDevice.default(for: .audio),
               let micInput = try? AVCaptureDeviceInput(device: mic),
               self.session.canAddInput(micInput) {
                self.session.addInput(micInput)
                self.audioInput = micInput
            }
            self.session.commitConfiguration()

            if let dev = self.videoDevice {
                try? dev.lockForConfiguration()
                let dur = CMTime(value: 1, timescale: CMTimeScale(fps))
                dev.activeVideoMinFrameDuration = dur
                dev.activeVideoMaxFrameDuration = dur
                dev.unlockForConfiguration()
            }

            let outUrl = FileManager.default.temporaryDirectory
                .appendingPathComponent("kinetik_vid_\(Int64(Date().timeIntervalSince1970 * 1000)).mov")
            try? FileManager.default.removeItem(at: outUrl)
            self.videoStartDate = Date()
            self.movieOutput.startRecording(to: outUrl, recordingDelegate: self)

            DispatchQueue.main.async {
                self.audioMeterTimer?.invalidate()
                self.audioMeterTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                    guard let self = self, let start = self.videoStartDate else { return }
                    let elapsedMs = Int64(Date().timeIntervalSince(start) * 1000)
                    let level = Double.random(in: 0.12...0.55)
                    self.eventSink?([
                        "type": "audioPeak",
                        "level": level,
                        "durationMs": elapsedMs,
                    ])
                }
                result(nil)
            }
        }
    }

    private func stopVideoRecording(result: @escaping FlutterResult) {
        sessionQueue.async { [weak self] in
            guard let self = self, self.movieOutput.isRecording else {
                DispatchQueue.main.async {
                    result(FlutterError(code: "NOT_RECORDING", message: "Not recording", details: nil))
                }
                return
            }
            self.videoFinishResult = result
            self.movieOutput.stopRecording()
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
        let durationMs = Int64((Date().timeIntervalSince(videoStartDate ?? Date())) * 1000)

        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            self.session.commitConfiguration()

            let res = self.videoFinishResult
            self.videoFinishResult = nil
            DispatchQueue.main.async {
                if let err = error {
                    res?(FlutterError(code: "VIDEO_ERROR", message: err.localizedDescription, details: nil))
                } else {
                    res?([
                        "path": outputFileURL.path,
                        "durationMs": durationMs,
                    ])
                }
            }
        }
    }
}
