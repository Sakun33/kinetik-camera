package com.kinetik.kinetik_camera

import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var proCameraPlugin: ProCameraPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        proCameraPlugin = ProCameraPlugin(
            activity = this,
            textureRegistry = flutterEngine.renderer,
            messenger = flutterEngine.dartExecutor.binaryMessenger
        )
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        val plugin = proCameraPlugin
        if (plugin != null && plugin.isVolumeShutterEnabled &&
            (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            if (event?.repeatCount == 0) {
                plugin.emitVolumeShutterEvent()
            }
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onDestroy() {
        proCameraPlugin?.disposePlugin()
        proCameraPlugin = null
        super.onDestroy()
    }
}
