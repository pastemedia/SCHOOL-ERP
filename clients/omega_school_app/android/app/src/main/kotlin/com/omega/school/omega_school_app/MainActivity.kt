package com.omega.school.omega_school_app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import android.media.AudioManager
import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var panel: android.app.Presentation? = null
    private var surface: android.widget.ImageView? = null
    private var channelId: String? = null

    private fun displays() = (getSystemService(DISPLAY_SERVICE) as android.hardware.display.DisplayManager)
        .getDisplays(android.hardware.display.DisplayManager.DISPLAY_CATEGORY_PRESENTATION)

    private fun stopPanel() {
        surface?.setImageDrawable(null)
        surface = null
        channelId = null
        panel?.dismiss()
        panel = null
    }

    override fun onPause() {
        stopPanel()
        super.onPause()
    }

    private fun project(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("session")
        when (call.method) {
            "panelList" -> result.success(displays().map { mapOf("id" to it.displayId, "name" to it.name) })
            "panelStart" -> {
                val target = displays().firstOrNull { it.displayId == call.argument<Int>("display") }
                if (target == null || !hasWindowFocus()) { result.success(false); return }
                stopPanel()
                try {
                    val window = android.app.Presentation(this, target)
                    val view = android.widget.ImageView(window.context)
                    view.setBackgroundColor(android.graphics.Color.BLACK)
                    window.setContentView(view)
                    window.setOnDismissListener {
                        if (panel === window) { panel = null; surface = null; channelId = null }
                    }
                    window.show()
                    panel = window
                    surface = view
                    channelId = id
                    result.success(true)
                } catch (e: WindowManager.InvalidDisplayException) { result.success(false) }
            }
            "panelFrame" -> {
                if (id != channelId || panel?.isShowing != true) { result.success(false); return }
                val data = call.argument<ByteArray>("image")!!
                val bitmap = android.graphics.BitmapFactory.decodeByteArray(data, 0, data.size)
                surface?.setImageBitmap(bitmap)
                result.success(bitmap != null)
            }
            "panelStop" -> {
                if (id == channelId) stopPanel()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }
    private fun openPresentation(result: MethodChannel.Result) {
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                type = "application/vnd.openxmlformats-officedocument.presentationml.presentation"
                addCategory(Intent.CATEGORY_OPENABLE)
            }, 4512)
            result.success(true)
        } catch (e: ActivityNotFoundException) { result.success(false) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 4512) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        if (resultCode != RESULT_OK) return
        val uri = data?.data ?: return
        if (uri.scheme != "content") return
        try {
            startActivity(Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.openxmlformats-officedocument.presentationml.presentation")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            })
        } catch (e: ActivityNotFoundException) {
            android.widget.Toast.makeText(this, "Install a PowerPoint viewer", android.widget.Toast.LENGTH_LONG).show()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "omega/display").setMethodCallHandler { call, result ->
            if (call.method.startsWith("panel")) { project(call, result); return@setMethodCallHandler }
            val audio = getSystemService(AUDIO_SERVICE) as AudioManager
            val music = AudioManager.STREAM_MUSIC
            val maxVolume = audio.getStreamMaxVolume(music).coerceAtLeast(1)
            if (call.method == "recognize") {
                recognizeWriting(call.argument<List<List<Double>>>("lines")!!, result)
            } else if (call.method == "presentation") {
                openPresentation(result)
            } else if (call.method == "status") {
                result.success(mapOf(
                    "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
                    "android" to Build.VERSION.RELEASE,
                    "freeMB" to filesDir.usableSpace / 1048576L,
                    "brightness" to window.attributes.screenBrightness.toDouble(),
                    "volume" to audio.getStreamVolume(music),
                    "maximum" to maxVolume,
                    "fixed" to audio.isVolumeFixed,
                    "awake" to ((window.attributes.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0)
                ))
            } else if (call.method == "apply") {
                val brightness = call.argument<Double>("brightness") ?: -1.0
                window.attributes = window.attributes.apply {
                    screenBrightness = if (brightness < 0) -1f else brightness.coerceIn(0.1, 1.0).toFloat()
                }
                if (call.argument<Boolean>("awake") == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                val volume = call.argument<Int>("volume")
                try {
                    if (!audio.isVolumeFixed && volume != null) {
                        audio.setStreamVolume(music, volume.coerceIn(0, maxVolume), AudioManager.FLAG_SHOW_UI)
                    }
                    result.success(true)
                } catch (e: SecurityException) {
                    result.error("volume", "Volume controlled by the device", null)
                }
            } else if (call.method != "castSettings") {
                result.notImplemented()
            } else {
                try {
                    startActivity(Intent(Settings.ACTION_CAST_SETTINGS))
                    result.success(true)
                } catch (e: ActivityNotFoundException) {
                    result.success(false)
                } catch (e: SecurityException) {
                    result.success(false)
                }
            }
        }
    }
}
