package com.marv.marv

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.SystemClock
import android.speech.RecognizerIntent
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowManager
import androidx.core.view.InputDeviceCompat
import androidx.core.view.MotionEventCompat
import androidx.core.view.ViewConfigurationCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val OS_CHANNEL = "com.marv.browser/os"
        private const val NATIVE_INPUT_CHANNEL = "com.marv.browser/native_input"
        private const val WEAR_OS_CHANNEL = "com.marv.wear/os"
        private const val WEAR_ROTARY_CHANNEL = "com.marv.wear/rotary"
        private const val VOICE_REQUEST_CODE = 7401
    }

    private var osChannel: MethodChannel? = null
    private var initialUrl: String? = null
    private var rotarySink: EventChannel.EventSink? = null
    private var pendingVoiceResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initialUrl = extractIncomingUrl(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        osChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OS_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecureFlag" -> {
                        val secure = call.argument<Boolean>("secure") ?: false
                        runOnUiThread {
                            if (secure) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
                        result.success(true)
                    }

                    "getInitialUrl" -> {
                        val url = initialUrl
                        initialUrl = null
                        result.success(url)
                    }

                    else -> result.notImplemented()
                }
            }
        }

        // Wear OS Rotary Crown EventChannel (Pixel Watch 5 RSB)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, WEAR_ROTARY_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    rotarySink = events
                }

                override fun onCancel(arguments: Any?) {
                    rotarySink = null
                }
            })

        // Wear OS Native Bridge: hardware detection, voice dictation & phone handoff
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WEAR_OS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isWatchDevice" -> {
                        result.success(
                            packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH),
                        )
                    }

                    "startVoiceInput" -> {
                        val prompt = call.argument<String>("prompt") ?: "Search or ask Marvin"
                        launchVoiceRecognition(prompt, result)
                    }

                    "openOnPhone" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (url.isEmpty()) {
                            result.success(false)
                        } else {
                            WearHandoffHelper.openOnPhone(this, url) { ok ->
                                result.success(ok)
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // Phase 2 Native Touch Synthesis for canvas & cross-origin iframe fallback
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NATIVE_INPUT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCapabilities" -> {
                        result.success(
                            mapOf(
                                "platform" to "android",
                                "supportsMotionEventSynthesis" to true,
                                "phase2Ready" to true,
                            ),
                        )
                    }

                    "dispatchTap" -> {
                        val x = (call.argument<Double>("x") ?: 0.0).toFloat()
                        val y = (call.argument<Double>("y") ?: 0.0).toFloat()
                        runOnUiThread {
                            val downTime = SystemClock.uptimeMillis()
                            val down = MotionEvent.obtain(
                                downTime,
                                downTime,
                                MotionEvent.ACTION_DOWN,
                                x,
                                y,
                                0,
                            )
                            val up = MotionEvent.obtain(
                                downTime,
                                downTime + 45L,
                                MotionEvent.ACTION_UP,
                                x,
                                y,
                                0,
                            )
                            window.decorView.dispatchTouchEvent(down)
                            window.decorView.dispatchTouchEvent(up)
                            down.recycle()
                            up.recycle()
                        }
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onGenericMotionEvent(event: MotionEvent?): Boolean {
        if (event != null &&
            event.action == MotionEvent.ACTION_SCROLL &&
            event.isFromSource(InputDeviceCompat.SOURCE_ROTARY_ENCODER)
        ) {
            val rawDelta = -event.getAxisValue(MotionEventCompat.AXIS_SCROLL)
            val scrollFactor = ViewConfigurationCompat.getScaledVerticalScrollFactor(
                ViewConfiguration.get(this),
                this,
            )
            val deltaPx = (rawDelta * scrollFactor).toDouble()
            if (deltaPx != 0.0 && rotarySink != null) {
                rotarySink?.success(deltaPx)
                return true
            }
        }
        return super.onGenericMotionEvent(event)
    }

    @Suppress("DEPRECATION")
    private fun launchVoiceRecognition(prompt: String, result: MethodChannel.Result) {
        pendingVoiceResult?.success(null)
        pendingVoiceResult = result
        try {
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                )
                putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
            }
            startActivityForResult(intent, VOICE_REQUEST_CODE)
        } catch (_: Exception) {
            pendingVoiceResult = null
            result.success(null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == VOICE_REQUEST_CODE) {
            val pending = pendingVoiceResult
            pendingVoiceResult = null
            val spoken = if (resultCode == Activity.RESULT_OK) {
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            } else {
                null
            }
            pending?.success(spoken)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val incoming = extractIncomingUrl(intent)
        if (incoming != null) {
            osChannel?.invokeMethod("onNewUrl", incoming)
        }
    }

    private fun extractIncomingUrl(intent: Intent?): String? {
        if (intent == null) return null
        if (intent.action == Intent.ACTION_VIEW) {
            val data = intent.dataString ?: return null
            if (data.startsWith("http://") || data.startsWith("https://") || data.startsWith("marv://")) {
                return data
            }
        }
        return null
    }
}
