package com.kinetik.kinetik_camera

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.hardware.camera2.*
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.RggbChannelVector
import android.hardware.camera2.params.SessionConfiguration
import android.media.Image
import android.media.ImageReader
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Range
import android.util.Rational
import android.util.Size
import android.view.Surface
import android.view.WindowManager
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

class ProCameraPlugin(
    private val activity: Activity,
    private val textureRegistry: TextureRegistry,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val methodChannel = MethodChannel(messenger, "com.kinetik.camera/engine")
    private val eventChannel = EventChannel(messenger, "com.kinetik.camera/telemetry")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val audioPool = CameraAudioPool(activity.applicationContext)
    private val cameraManager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager

    private var eventSink: EventChannel.EventSink? = null
    private var backgroundThread: HandlerThread? = null
    private var backgroundHandler: Handler? = null

    private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var previewSurface: Surface? = null
    private var previewSize: Size = Size(1920, 1080)

    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var previewBuilder: CaptureRequest.Builder? = null

    private var jpegImageReader: ImageReader? = null
    private var rawImageReader: ImageReader? = null
    private var telemetryImageReader: ImageReader? = null

    private var currentLensId: String = "0"
    private var currentCharacteristics: CameraCharacteristics? = null
    private var availableLenses: List<Map<String, Any>> = emptyList()

    // Exposure & shooting state
    private var exposureMode: String = "auto" // auto | manual | shutterPriority | isoPriority
    private var evBias: Double = 0.0
    private var manualIso: Int = 200
    private var manualShutterNs: Long = 8_333_333L // ~1/120s
    private var wbAuto: Boolean = true
    private var wbKelvin: Int = 5500
    private var wbTint: Double = 0.0
    private var focusAuto: Boolean = true
    private var manualFocusNormalized: Double = 0.75 // 0=macro, 1=infinity
    private var flashMode: String = "off" // off | auto | on | torch
    private var currentZoom: Float = 1.0f

    // Telemetry cache
    private var lastFrameAnalyzeMs: Long = 0L
    private var lastActualIso: Int = 100
    private var lastActualExposureNs: Long = 16_666_666L
    private var lastActualFocusDist: Float = 0.0f
    private var lastSceneLuma: Double = 0.45

    // Capture synchronization
    private var pendingCaptureResult: MethodChannel.Result? = null
    private var pendingCaptureWantRaw: Boolean = false
    private val pendingJpegFiles = mutableListOf<String>()
    private val pendingRawFiles = mutableListOf<String>()
    private val captureResultsByTs = ConcurrentHashMap<Long, TotalCaptureResult>()
    private val rawImagesByTs = ConcurrentHashMap<Long, Image>()
    private var expectedShotCount: Int = 1
    private var receivedJpegCount: Int = 0
    private var receivedRawCount: Int = 0

    // Video recording
    private var mediaRecorder: MediaRecorder? = null
    private var videoOutputFile: File? = null
    private var videoStartMs: Long = 0L
    private var isRecordingVideo: Boolean = false
    private var audioLevelRunnable: Runnable? = null

    var isVolumeShutterEnabled: Boolean = true
        private set

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        startBackgroundThread()
    }

    private fun startBackgroundThread() {
        if (backgroundThread != null) return
        backgroundThread = HandlerThread("KinetikCameraThread").also { it.start() }
        backgroundHandler = Handler(backgroundThread!!.looper)
    }

    private fun stopBackgroundThread() {
        backgroundThread?.quitSafely()
        try {
            backgroundThread?.join(1500)
        } catch (_: InterruptedException) {
        }
        backgroundThread = null
        backgroundHandler = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    fun emitVolumeShutterEvent() {
        mainHandler.post {
            eventSink?.success(mapOf("type" to "volumeShutter"))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> handleInitialize(call, result)
            "dispose" -> {
                closeCamera()
                result.success(null)
            }
            "switchLens" -> {
                val lensId = call.argument<String>("lensId")
                if (lensId == null) {
                    result.error("INVALID_ARGS", "Missing lensId", null)
                    return
                }
                currentLensId = lensId
                openSelectedCamera(result)
            }
            "setExposureMode" -> {
                exposureMode = call.argument<String>("mode") ?: "auto"
                evBias = call.argument<Double>("ev") ?: evBias
                manualIso = call.argument<Int>("iso") ?: manualIso
                val shutterObj = call.argument<Number>("shutterNs")
                if (shutterObj != null) {
                    manualShutterNs = shutterObj.toLong()
                }
                applyRepeatingRequest()
                result.success(null)
            }
            "setWhiteBalance" -> {
                wbAuto = call.argument<Boolean>("auto") ?: true
                wbKelvin = call.argument<Int>("kelvin") ?: 5500
                wbTint = call.argument<Double>("tint") ?: 0.0
                applyRepeatingRequest()
                result.success(null)
            }
            "setFocus" -> {
                focusAuto = call.argument<Boolean>("auto") ?: true
                manualFocusNormalized = call.argument<Double>("distanceNormalized") ?: manualFocusNormalized
                val tapX = call.argument<Double>("tapX")
                val tapY = call.argument<Double>("tapY")
                if (focusAuto && tapX != null && tapY != null) {
                    triggerTapFocus(tapX.toFloat(), tapY.toFloat())
                } else {
                    applyRepeatingRequest()
                }
                result.success(null)
            }
            "setFlashMode" -> {
                flashMode = call.argument<String>("mode") ?: "off"
                applyRepeatingRequest()
                result.success(null)
            }
            "setZoom" -> {
                currentZoom = (call.argument<Double>("zoom") ?: 1.0).toFloat()
                applyRepeatingRequest()
                result.success(null)
            }
            "capturePhoto" -> handleCapturePhoto(call, result)
            "startVideoRecording" -> handleStartVideoRecording(call, result)
            "stopVideoRecording" -> handleStopVideoRecording(result)
            "playSound" -> {
                val category = call.argument<String>("category") ?: "dial_tick"
                val respectMute = call.argument<Boolean>("respectMute") ?: true
                val volume = (call.argument<Double>("volume") ?: 0.85).toFloat()
                audioPool.play(category, respectMute, volume)
                result.success(null)
            }
            "setVolumeShutterEnabled" -> {
                isVolumeShutterEnabled = call.argument<Boolean>("enabled") ?: true
                result.success(null)
            }
            "setKeepScreenAwake" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                mainHandler.post {
                    if (enabled) {
                        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleInitialize(call: MethodCall, result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA)
            != PackageManager.PERMISSION_GRANTED
        ) {
            result.error("PERMISSION_DENIED", "Camera permission not granted", null)
            return
        }

        startBackgroundThread()
        discoverLenses()
        if (availableLenses.isEmpty()) {
            result.error("NO_CAMERA", "No cameras discovered on device", null)
            return
        }

        val requestedLens = call.argument<String>("lensId")
        currentLensId = if (requestedLens != null && availableLenses.any { it["id"] == requestedLens }) {
            requestedLens
        } else {
            availableLenses.firstOrNull { it["facing"] == "back" && it["role"] == "wide" }?.get("id") as? String
                ?: availableLenses.first()["id"] as String
        }

        if (textureEntry == null) {
            textureEntry = textureRegistry.createSurfaceTexture()
        }
        openSelectedCamera(result)
    }

    private fun discoverLenses() {
        val list = mutableListOf<Map<String, Any>>()
        try {
            val ids = cameraManager.cameraIdList
            for (id in ids) {
                val chars = cameraManager.getCameraCharacteristics(id)
                val facingInt = chars.get(CameraCharacteristics.LENS_FACING) ?: continue
                val facing = when (facingInt) {
                    CameraCharacteristics.LENS_FACING_FRONT -> "front"
                    CameraCharacteristics.LENS_FACING_BACK -> "back"
                    else -> "external"
                }
                val focalLengths = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                val primaryFocal = focalLengths?.firstOrNull() ?: 4.2f
                val sensorSize = chars.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                val equiv35mm = if (sensorSize != null && sensorSize.width > 0f) {
                    (primaryFocal * 36.0f / sensorSize.width).roundToInt()
                } else {
                    24
                }
                val (role, label, zoomFactor) = when {
                    facing == "front" -> Triple("front", "FRONT", 1.0)
                    equiv35mm <= 18 -> Triple("ultraWide", "0.5x", 0.5)
                    equiv35mm >= 44 -> Triple("telephoto", "${(equiv35mm / 24.0).roundToInt().coerceAtLeast(2)}x", equiv35mm / 24.0)
                    else -> Triple("wide", "1x", 1.0)
                }
                val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
                val supportsRaw = caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_RAW)
                val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                val minFocusDist = chars.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f

                list.add(
                    mapOf(
                        "id" to id,
                        "facing" to facing,
                        "role" to role,
                        "label" to label,
                        "focalLengthMm" to primaryFocal.toDouble(),
                        "equiv35mm" to equiv35mm,
                        "zoomFactor" to zoomFactor,
                        "supportsRaw" to supportsRaw,
                        "hasFlash" to hasFlash,
                        "minFocusDistance" to minFocusDist.toDouble(),
                    )
                )
            }
        } catch (_: Exception) {
        }
        availableLenses = list
    }

    @SuppressLint("MissingPermission")
    private fun openSelectedCamera(result: MethodChannel.Result) {
        closeCameraSessionOnly()
        val handler = backgroundHandler ?: return
        try {
            val chars = cameraManager.getCameraCharacteristics(currentLensId)
            currentCharacteristics = chars
            val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)

            val previewSizes = map?.getOutputSizes(SurfaceTexture::class.java) ?: arrayOf(Size(1920, 1080))
            previewSize = chooseOptimalSize(previewSizes, 1920, 1080)

            val surfaceTex = textureEntry!!.surfaceTexture()
            surfaceTex.setDefaultBufferSize(previewSize.width, previewSize.height)
            previewSurface?.release()
            previewSurface = Surface(surfaceTex)

            val jpegSizes = map?.getOutputSizes(ImageFormat.JPEG) ?: arrayOf(Size(4032, 3024))
            val bestJpeg = jpegSizes.maxByOrNull { it.width.toLong() * it.height.toLong() } ?: Size(4032, 3024)
            jpegImageReader?.close()
            jpegImageReader = ImageReader.newInstance(bestJpeg.width, bestJpeg.height, ImageFormat.JPEG, 4).apply {
                setOnImageAvailableListener({ reader ->
                    val img = reader.acquireNextImage() ?: return@setOnImageAvailableListener
                    handleJpegImageAvailable(img)
                }, handler)
            }

            val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
            val supportsRaw = caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_RAW)
            rawImageReader?.close()
            rawImageReader = null
            if (supportsRaw) {
                val rawSizes = map?.getOutputSizes(ImageFormat.RAW_SENSOR)
                val bestRaw = rawSizes?.maxByOrNull { it.width.toLong() * it.height.toLong() }
                if (bestRaw != null) {
                    rawImageReader = ImageReader.newInstance(bestRaw.width, bestRaw.height, ImageFormat.RAW_SENSOR, 4).apply {
                        setOnImageAvailableListener({ reader ->
                            val img = reader.acquireNextImage() ?: return@setOnImageAvailableListener
                            handleRawImageAvailable(img)
                        }, handler)
                    }
                }
            }

            telemetryImageReader?.close()
            telemetryImageReader = ImageReader.newInstance(320, 240, ImageFormat.YUV_420_888, 2).apply {
                setOnImageAvailableListener({ reader ->
                    val img = reader.acquireNextImage() ?: return@setOnImageAvailableListener
                    try {
                        analyzeTelemetryFrame(img)
                    } finally {
                        img.close()
                    }
                }, handler)
            }

            cameraManager.openCamera(currentLensId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    cameraDevice = camera
                    createPreviewSession(result)
                }

                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    if (cameraDevice === camera) cameraDevice = null
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    if (cameraDevice === camera) cameraDevice = null
                    mainHandler.post {
                        try {
                            result.error("CAMERA_OPEN_ERROR", "Camera error code: $error", null)
                        } catch (_: Exception) {
                        }
                    }
                }
            }, handler)
        } catch (e: Exception) {
            mainHandler.post {
                result.error("OPEN_FAILED", e.message, null)
            }
        }
    }

    private fun createPreviewSession(pendingOpenResult: MethodChannel.Result?) {
        val device = cameraDevice ?: return
        val surface = previewSurface ?: return
        val handler = backgroundHandler ?: return
        val surfaces = mutableListOf<Surface>(surface)
        jpegImageReader?.surface?.let { surfaces.add(it) }
        rawImageReader?.surface?.let { surfaces.add(it) }
        telemetryImageReader?.surface?.let { surfaces.add(it) }

        try {
            val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
            builder.addTarget(surface)
            telemetryImageReader?.surface?.let { builder.addTarget(it) }
            previewBuilder = builder
            configureBuilderControls(builder)

            val callback = object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    captureSession = session
                    applyRepeatingRequest()
                    if (pendingOpenResult != null) {
                        val payload = buildLensInitResponse()
                        mainHandler.post {
                            try {
                                pendingOpenResult.success(payload)
                            } catch (_: Exception) {
                            }
                        }
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    if (pendingOpenResult != null) {
                        mainHandler.post {
                            try {
                                pendingOpenResult.error("SESSION_FAILED", "Preview session configuration failed", null)
                            } catch (_: Exception) {
                            }
                        }
                    }
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val configs = surfaces.map { OutputConfiguration(it) }
                val sessionConfig = SessionConfiguration(
                    SessionConfiguration.SESSION_REGULAR,
                    configs,
                    Executors.newSingleThreadExecutor(),
                    callback
                )
                device.createCaptureSession(sessionConfig)
            } else {
                @Suppress("DEPRECATION")
                device.createCaptureSession(surfaces, callback, handler)
            }
        } catch (e: Exception) {
            if (pendingOpenResult != null) {
                mainHandler.post {
                    try {
                        pendingOpenResult.error("SESSION_EXCEPTION", e.message, null)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }

    private fun buildLensInitResponse(): Map<String, Any> {
        val chars = currentCharacteristics
        val isoRange = chars?.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE) ?: Range(50, 3200)
        val expRange = chars?.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
            ?: Range(100_000L, 1_000_000_000L)
        val minFocus = chars?.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0.0f
        val maxZoom = chars?.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 4.0f
        val caps = chars?.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
        val supportsRaw = caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_RAW)

        return mapOf(
            "textureId" to (textureEntry?.id() ?: -1L),
            "previewWidth" to previewSize.width,
            "previewHeight" to previewSize.height,
            "activeLensId" to currentLensId,
            "lenses" to availableLenses,
            "isoMin" to isoRange.lower,
            "isoMax" to isoRange.upper,
            "exposureMinNs" to expRange.lower,
            "exposureMaxNs" to expRange.upper,
            "minFocusDistance" to minFocus.toDouble(),
            "maxZoom" to maxZoom.toDouble(),
            "supportsRaw" to supportsRaw,
        )
    }

    private fun configureBuilderControls(builder: CaptureRequest.Builder) {
        val chars = currentCharacteristics ?: return

        // Exposure
        val isoRange = chars.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE) ?: Range(50, 3200)
        val expRange = chars.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
            ?: Range(100_000L, 1_000_000_000L)

        when (exposureMode) {
            "auto" -> {
                builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
                val step = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP) ?: Rational(1, 3)
                val evRange = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE) ?: Range(-6, 6)
                val stepFloat = step.toFloat().let { if (it <= 0f) 0.333f else it }
                val comp = (evBias / stepFloat).roundToInt().coerceIn(evRange.lower, evRange.upper)
                builder.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, comp)
            }
            "manual" -> {
                builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_OFF)
                builder.set(CaptureRequest.SENSOR_SENSITIVITY, manualIso.coerceIn(isoRange.lower, isoRange.upper))
                builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, manualShutterNs.coerceIn(expRange.lower, expRange.upper))
            }
            "shutterPriority" -> {
                builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_OFF)
                val clampedExp = manualShutterNs.coerceIn(expRange.lower, expRange.upper)
                val targetIso = computePriorityIso(clampedExp, isoRange)
                manualIso = targetIso
                builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, clampedExp)
                builder.set(CaptureRequest.SENSOR_SENSITIVITY, targetIso)
            }
            "isoPriority" -> {
                builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_OFF)
                val clampedIso = manualIso.coerceIn(isoRange.lower, isoRange.upper)
                val targetExp = computePriorityShutter(clampedIso, expRange)
                manualShutterNs = targetExp
                builder.set(CaptureRequest.SENSOR_SENSITIVITY, clampedIso)
                builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, targetExp)
            }
        }

        // White Balance
        if (wbAuto) {
            builder.set(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.CONTROL_AWB_MODE_AUTO)
        } else {
            builder.set(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.CONTROL_AWB_MODE_OFF)
            builder.set(CaptureRequest.COLOR_CORRECTION_MODE, CaptureRequest.COLOR_CORRECTION_MODE_TRANSFORM_MATRIX)
            builder.set(CaptureRequest.COLOR_CORRECTION_GAINS, kelvinToRggbGains(wbKelvin, wbTint))
        }

        // Focus
        val minFocus = chars.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
        if (focusAuto || minFocus <= 0f) {
            builder.set(
                CaptureRequest.CONTROL_AF_MODE,
                if (isRecordingVideo) CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO
                else CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
            )
        } else {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_OFF)
            val diopters = ((1.0 - manualFocusNormalized.coerceIn(0.0, 1.0)) * minFocus).toFloat()
            builder.set(CaptureRequest.LENS_FOCUS_DISTANCE, diopters)
        }

        // Flash / Torch
        when (flashMode) {
            "torch" -> builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
            "on" -> {
                builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_SINGLE)
                if (exposureMode == "auto") {
                    builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON_ALWAYS_FLASH)
                }
            }
            "auto" -> {
                builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
                if (exposureMode == "auto") {
                    builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON_AUTO_FLASH)
                }
            }
            else -> builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
        }

        // Zoom
        val maxZoom = chars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1.0f
        val clampedZoom = currentZoom.coerceIn(1.0f, maxZoom)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, clampedZoom)
        } else {
            val activeArray = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            if (activeArray != null && clampedZoom > 1.0f) {
                val w = (activeArray.width() / clampedZoom).roundToInt()
                val h = (activeArray.height() / clampedZoom).roundToInt()
                val left = (activeArray.width() - w) / 2
                val top = (activeArray.height() - h) / 2
                builder.set(CaptureRequest.SCALER_CROP_REGION, Rect(left, top, left + w, top + h))
            }
        }
    }

    private fun computePriorityIso(targetShutterNs: Long, isoRange: Range<Int>): Int {
        val currentEvProduct = lastActualIso.toDouble() * lastActualExposureNs.toDouble()
        val desiredProduct = currentEvProduct * (2.0.pow(evBias))
        val idealIso = (desiredProduct / max(1L, targetShutterNs).toDouble()).roundToInt()
        return idealIso.coerceIn(isoRange.lower, isoRange.upper)
    }

    private fun computePriorityShutter(targetIso: Int, expRange: Range<Long>): Long {
        val currentEvProduct = lastActualIso.toDouble() * lastActualExposureNs.toDouble()
        val desiredProduct = currentEvProduct * (2.0.pow(evBias))
        val idealExp = (desiredProduct / max(1, targetIso).toDouble()).toLong()
        return idealExp.coerceIn(expRange.lower, expRange.upper)
    }

    private fun kelvinToRggbGains(kelvin: Int, tint: Double): RggbChannelVector {
        val temp = (kelvin.coerceIn(2000, 10000)) / 100.0
        val r: Double = if (temp <= 66.0) {
            255.0
        } else {
            (329.698727446 * (temp - 60.0).pow(-0.1332047592)).coerceIn(1.0, 255.0)
        }
        val g: Double = if (temp <= 66.0) {
            (99.4708025861 * ln(temp) - 161.1195681661).coerceIn(1.0, 255.0)
        } else {
            (288.1221695283 * (temp - 60.0).pow(-0.0755148492)).coerceIn(1.0, 255.0)
        }
        val b: Double = when {
            temp >= 66.0 -> 255.0
            temp <= 19.0 -> 1.0
            else -> (138.5177312231 * ln(temp - 10.0) - 305.0447927307).coerceIn(1.0, 255.0)
        }
        // Invert Planckian tint for white-balance gains
        val rGain = (255.0 / r * 1.45 * (1.0 + tint * 0.15)).toFloat().coerceIn(0.6f, 4.0f)
        val gGain = (255.0 / g * 1.0 * (1.0 - tint * 0.12)).toFloat().coerceIn(0.6f, 4.0f)
        val bGain = (255.0 / b * 1.35 * (1.0 + tint * 0.15)).toFloat().coerceIn(0.6f, 4.0f)
        return RggbChannelVector(rGain, gGain, gGain, bGain)
    }

    private fun applyRepeatingRequest() {
        val session = captureSession ?: return
        val builder = previewBuilder ?: return
        val handler = backgroundHandler ?: return
        try {
            configureBuilderControls(builder)
            session.setRepeatingRequest(builder.build(), object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(
                    session: CameraCaptureSession,
                    request: CaptureRequest,
                    result: TotalCaptureResult
                ) {
                    result.get(CaptureResult.SENSOR_SENSITIVITY)?.let { lastActualIso = it }
                    result.get(CaptureResult.SENSOR_EXPOSURE_TIME)?.let { lastActualExposureNs = it }
                    result.get(CaptureResult.LENS_FOCUS_DISTANCE)?.let { lastActualFocusDist = it }
                }
            }, handler)
        } catch (_: Exception) {
        }
    }

    private fun triggerTapFocus(normX: Float, normY: Float) {
        val session = captureSession ?: return
        val builder = previewBuilder ?: return
        val chars = currentCharacteristics ?: return
        val handler = backgroundHandler ?: return
        val activeArray = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE) ?: return

        val cx = (normX.coerceIn(0f, 1f) * activeArray.width()).roundToInt()
        val cy = (normY.coerceIn(0f, 1f) * activeArray.height()).roundToInt()
        val half = min(activeArray.width(), activeArray.height()) / 10
        val region = android.hardware.camera2.params.MeteringRectangle(
            max(0, cx - half),
            max(0, cy - half),
            half * 2,
            half * 2,
            android.hardware.camera2.params.MeteringRectangle.METERING_WEIGHT_MAX
        )

        try {
            configureBuilderControls(builder)
            builder.set(CaptureRequest.CONTROL_AF_REGIONS, arrayOf(region))
            if (exposureMode == "auto") {
                builder.set(CaptureRequest.CONTROL_AE_REGIONS, arrayOf(region))
            }
            builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_START)
            session.capture(builder.build(), null, handler)
            builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
            applyRepeatingRequest()
        } catch (_: Exception) {
        }
    }

    private fun analyzeTelemetryFrame(image: Image) {
        val now = System.currentTimeMillis()
        if (now - lastFrameAnalyzeMs < 85L) return
        lastFrameAnalyzeMs = now

        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]
        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer

        val width = image.width
        val height = image.height
        val yRowStride = yPlane.rowStride
        val uvRowStride = uPlane.rowStride
        val uvPixStride = uPlane.pixelStride

        val lumaBins = IntArray(32)
        val redBins = IntArray(32)
        val greenBins = IntArray(32)
        val blueBins = IntArray(32)
        var samples = 0
        var lumaSum = 0.0
        var highlightClip = 0
        var shadowClip = 0

        var yRow = 0
        while (yRow < height) {
            var xCol = 0
            while (xCol < width) {
                val yIdx = yRow * yRowStride + xCol
                val uvIdx = (yRow / 2) * uvRowStride + (xCol / 2) * uvPixStride
                if (yIdx < yBuf.limit() && uvIdx < uBuf.limit() && uvIdx < vBuf.limit()) {
                    val yVal = (yBuf.get(yIdx).toInt() and 0xFF)
                    val uVal = (uBuf.get(uvIdx).toInt() and 0xFF) - 128
                    val vVal = (vBuf.get(uvIdx).toInt() and 0xFF) - 128
                    val r = (yVal + (1.370705 * vVal)).roundToInt().coerceIn(0, 255)
                    val g = (yVal - (0.337633 * uVal) - (0.698001 * vVal)).roundToInt().coerceIn(0, 255)
                    val b = (yVal + (1.732446 * uVal)).roundToInt().coerceIn(0, 255)

                    lumaBins[(yVal * 31) / 255]++
                    redBins[(r * 31) / 255]++
                    greenBins[(g * 31) / 255]++
                    blueBins[(b * 31) / 255]++

                    if (yVal >= 247) highlightClip++
                    if (yVal <= 8) shadowClip++
                    lumaSum += yVal / 255.0
                    samples++
                }
                xCol += 8
            }
            yRow += 8
        }

        if (samples == 0) return
        lastSceneLuma = lumaSum / samples

        fun normBins(bins: IntArray): List<Double> {
            val peak = bins.maxOrNull()?.coerceAtLeast(1) ?: 1
            return bins.map { it.toDouble() / peak.toDouble() }
        }

        val payload = mapOf(
            "type" to "telemetry",
            "luma" to normBins(lumaBins),
            "r" to normBins(redBins),
            "g" to normBins(greenBins),
            "b" to normBins(blueBins),
            "iso" to lastActualIso,
            "shutterNs" to lastActualExposureNs,
            "focusDistance" to lastActualFocusDist.toDouble(),
            "highlightClipPct" to (highlightClip.toDouble() / samples),
            "shadowClipPct" to (shadowClip.toDouble() / samples),
        )
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun handleCapturePhoto(call: MethodCall, result: MethodChannel.Result) {
        val device = cameraDevice
        val session = captureSession
        val jpegReader = jpegImageReader
        val handler = backgroundHandler
        if (device == null || session == null || jpegReader == null || handler == null) {
            result.error("NOT_READY", "Camera session is not ready", null)
            return
        }
        if (pendingCaptureResult != null) {
            result.error("BUSY", "Another photo capture is already in progress", null)
            return
        }

        val saveDng = call.argument<Boolean>("saveDng") ?: false
        val offsets = call.argument<List<Double>>("bracketEvOffsets") ?: listOf(0.0)

        pendingCaptureResult = result
        pendingCaptureWantRaw = saveDng && rawImageReader != null
        pendingJpegFiles.clear()
        pendingRawFiles.clear()
        captureResultsByTs.clear()
        rawImagesByTs.clear()
        expectedShotCount = offsets.size.coerceAtLeast(1)
        receivedJpegCount = 0
        receivedRawCount = 0

        try {
            val requests = mutableListOf<CaptureRequest>()
            for (offset in offsets) {
                val reqBuilder = device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
                reqBuilder.addTarget(jpegReader.surface)
                if (pendingCaptureWantRaw) {
                    rawImageReader?.surface?.let { reqBuilder.addTarget(it) }
                }
                configureBuilderControls(reqBuilder)
                if (offset != 0.0) {
                    val chars = currentCharacteristics
                    if (exposureMode == "auto" && chars != null) {
                        val step = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)?.toFloat() ?: 0.333f
                        val evRange = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE) ?: Range(-6, 6)
                        val comp = ((evBias + offset) / max(0.1f, step)).roundToInt().coerceIn(evRange.lower, evRange.upper)
                        reqBuilder.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, comp)
                    } else if (chars != null) {
                        val expRange = chars.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
                            ?: Range(100_000L, 1_000_000_000L)
                        val scaledExp = (manualShutterNs.toDouble() * 2.0.pow(offset)).toLong()
                            .coerceIn(expRange.lower, expRange.upper)
                        reqBuilder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, scaledExp)
                    }
                }
                reqBuilder.set(CaptureRequest.JPEG_QUALITY, 96.toByte())
                requests.add(reqBuilder.build())
            }

            val captureCallback = object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(
                    session: CameraCaptureSession,
                    request: CaptureRequest,
                    totalResult: TotalCaptureResult
                ) {
                    val ts = totalResult.get(CaptureResult.SENSOR_TIMESTAMP)
                    if (ts != null) {
                        captureResultsByTs[ts] = totalResult
                        tryWritePendingDng(ts)
                    }
                }
            }

            if (requests.size == 1) {
                session.capture(requests[0], captureCallback, handler)
            } else {
                session.captureBurst(requests, captureCallback, handler)
            }
        } catch (e: Exception) {
            pendingCaptureResult = null
            result.error("CAPTURE_FAILED", e.message, null)
        }
    }

    private fun handleJpegImageAvailable(image: Image) {
        try {
            val buf = image.planes[0].buffer
            val bytes = ByteArray(buf.remaining())
            buf.get(bytes)
            val file = File(activity.cacheDir, "kinetik_${System.currentTimeMillis()}_${receivedJpegCount}.jpg")
            FileOutputStream(file).use { it.write(bytes) }
            synchronized(pendingJpegFiles) {
                pendingJpegFiles.add(file.absolutePath)
                receivedJpegCount++
            }
            checkCaptureCompletion()
        } catch (e: Exception) {
            failPendingCapture("JPEG_SAVE_ERROR", e.message ?: "Failed to save JPEG")
        } finally {
            image.close()
        }
    }

    private fun handleRawImageAvailable(image: Image) {
        val ts = image.timestamp
        rawImagesByTs[ts] = image
        tryWritePendingDng(ts)
    }

    private fun tryWritePendingDng(ts: Long) {
        val rawImage = rawImagesByTs[ts] ?: return
        val captureResult = captureResultsByTs[ts] ?: return
        val chars = currentCharacteristics ?: return
        rawImagesByTs.remove(ts)
        captureResultsByTs.remove(ts)

        try {
            val file = File(activity.cacheDir, "kinetik_raw_${System.currentTimeMillis()}_${receivedRawCount}.dng")
            DngCreator(chars, captureResult).use { dngCreator ->
                FileOutputStream(file).use { fos ->
                    dngCreator.writeImage(fos, rawImage)
                }
            }
            synchronized(pendingRawFiles) {
                pendingRawFiles.add(file.absolutePath)
                receivedRawCount++
            }
        } catch (_: Exception) {
            synchronized(pendingRawFiles) {
                receivedRawCount++
            }
        } finally {
            rawImage.close()
        }
        checkCaptureCompletion()
    }

    private fun checkCaptureCompletion() {
        val result = pendingCaptureResult ?: return
        val jpegsDone = receivedJpegCount >= expectedShotCount
        val rawsDone = !pendingCaptureWantRaw || receivedRawCount >= expectedShotCount
        if (!jpegsDone || !rawsDone) return

        pendingCaptureResult = null
        val lens = availableLenses.firstOrNull { it["id"] == currentLensId }
        val apertures = currentCharacteristics?.get(CameraCharacteristics.LENS_INFO_AVAILABLE_APERTURES)
        val payload = mapOf(
            "paths" to pendingJpegFiles.toList(),
            "rawPaths" to pendingRawFiles.toList(),
            "metadata" to mapOf(
                "iso" to lastActualIso,
                "shutterNs" to lastActualExposureNs,
                "kelvin" to wbKelvin,
                "focalLengthMm" to (lens?.get("focalLengthMm") ?: 4.2),
                "aperture" to (apertures?.firstOrNull()?.toDouble() ?: 1.8),
            )
        )
        mainHandler.post {
            result.success(payload)
        }
    }

    private fun failPendingCapture(code: String, message: String) {
        val res = pendingCaptureResult ?: return
        pendingCaptureResult = null
        mainHandler.post {
            res.error(code, message, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handleStartVideoRecording(call: MethodCall, result: MethodChannel.Result) {
        val device = cameraDevice
        val previewSurf = previewSurface
        val handler = backgroundHandler
        if (device == null || previewSurf == null || handler == null) {
            result.error("NOT_READY", "Camera not initialized for video", null)
            return
        }
        if (isRecordingVideo) {
            result.error("ALREADY_RECORDING", "Video recording already active", null)
            return
        }

        val fps = (call.argument<Int>("fps") ?: 30).coerceIn(24, 60)
        val width = call.argument<Int>("width") ?: 1920
        val height = call.argument<Int>("height") ?: 1080
        val recordAudio = (call.argument<Boolean>("recordAudio") ?: true) &&
            ContextCompat.checkSelfPermission(activity, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

        try {
            captureSession?.close()
            captureSession = null

            val outFile = File(activity.cacheDir, "kinetik_vid_${System.currentTimeMillis()}.mp4")
            videoOutputFile = outFile

            val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(activity)
            } else {
                MediaRecorder()
            }
            if (recordAudio) {
                recorder.setAudioSource(MediaRecorder.AudioSource.MIC)
            }
            recorder.setVideoSource(MediaRecorder.VideoSource.SURFACE)
            recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            recorder.setOutputFile(outFile.absolutePath)
            recorder.setVideoEncodingBitRate(if (width >= 3840) 32_000_000 else 16_000_000)
            recorder.setVideoFrameRate(fps)
            recorder.setVideoSize(width, height)
            recorder.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
            if (recordAudio) {
                recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                recorder.setAudioEncodingBitRate(192_000)
                recorder.setAudioSamplingRate(48_000)
            }
            recorder.prepare()
            mediaRecorder = recorder

            val recordSurface = recorder.surface
            val surfaces = mutableListOf(previewSurf, recordSurface)
            telemetryImageReader?.surface?.let { surfaces.add(it) }

            val recBuilder = device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD)
            recBuilder.addTarget(previewSurf)
            recBuilder.addTarget(recordSurface)
            telemetryImageReader?.surface?.let { recBuilder.addTarget(it) }
            recBuilder.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, Range(fps, fps))
            isRecordingVideo = true
            configureBuilderControls(recBuilder)
            previewBuilder = recBuilder

            val callback = object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    captureSession = session
                    applyRepeatingRequest()
                    recorder.start()
                    videoStartMs = System.currentTimeMillis()
                    startAudioPeakPolling()
                    mainHandler.post { result.success(null) }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    isRecordingVideo = false
                    mainHandler.post { result.error("VIDEO_SESSION_FAILED", "Failed to start recording session", null) }
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val configs = surfaces.map { OutputConfiguration(it) }
                device.createCaptureSession(
                    SessionConfiguration(
                        SessionConfiguration.SESSION_REGULAR,
                        configs,
                        Executors.newSingleThreadExecutor(),
                        callback
                    )
                )
            } else {
                device.createCaptureSession(surfaces, callback, handler)
            }
        } catch (e: Exception) {
            isRecordingVideo = false
            result.error("VIDEO_START_ERROR", e.message, null)
        }
    }

    private fun startAudioPeakPolling() {
        val runnable = object : Runnable {
            override fun run() {
                if (!isRecordingVideo) return
                val amp = try {
                    (mediaRecorder?.maxAmplitude ?: 0) / 32767.0
                } catch (_: Exception) {
                    0.0
                }
                eventSink?.success(
                    mapOf(
                        "type" to "audioPeak",
                        "level" to amp.coerceIn(0.0, 1.0),
                        "durationMs" to (System.currentTimeMillis() - videoStartMs),
                    )
                )
                mainHandler.postDelayed(this, 100L)
            }
        }
        audioLevelRunnable = runnable
        mainHandler.post(runnable)
    }

    private fun handleStopVideoRecording(result: MethodChannel.Result) {
        if (!isRecordingVideo) {
            result.error("NOT_RECORDING", "No active video recording", null)
            return
        }
        isRecordingVideo = false
        audioLevelRunnable?.let { mainHandler.removeCallbacks(it) }
        audioLevelRunnable = null
        val durationMs = System.currentTimeMillis() - videoStartMs
        val outPath = videoOutputFile?.absolutePath ?: ""
        try {
            captureSession?.stopRepeating()
            captureSession?.abortCaptures()
        } catch (_: Exception) {
        }
        try {
            mediaRecorder?.stop()
        } catch (_: Exception) {
        }
        try {
            mediaRecorder?.reset()
            mediaRecorder?.release()
        } catch (_: Exception) {
        }
        mediaRecorder = null
        captureSession?.close()
        captureSession = null
        createPreviewSession(null)
        result.success(
            mapOf(
                "path" to outPath,
                "durationMs" to durationMs,
            )
        )
    }

    private fun chooseOptimalSize(choices: Array<Size>, targetW: Int, targetH: Int): Size {
        val bigEnough = choices.filter {
            it.width <= targetW && it.height <= targetH &&
                abs(it.width.toDouble() / it.height - targetW.toDouble() / targetH) < 0.25
        }
        return bigEnough.maxByOrNull { it.width * it.height }
            ?: choices.minByOrNull { abs(it.width * it.height - targetW * targetH) }
            ?: Size(1280, 720)
    }

    private fun closeCameraSessionOnly() {
        isRecordingVideo = false
        audioLevelRunnable?.let { mainHandler.removeCallbacks(it) }
        try {
            captureSession?.close()
        } catch (_: Exception) {
        }
        captureSession = null
        try {
            cameraDevice?.close()
        } catch (_: Exception) {
        }
        cameraDevice = null
    }

    private fun closeCamera() {
        closeCameraSessionOnly()
        jpegImageReader?.close()
        jpegImageReader = null
        rawImageReader?.close()
        rawImageReader = null
        telemetryImageReader?.close()
        telemetryImageReader = null
        previewSurface?.release()
        previewSurface = null
        textureEntry?.release()
        textureEntry = null
    }

    fun disposePlugin() {
        closeCamera()
        audioPool.release()
        stopBackgroundThread()
    }
}
