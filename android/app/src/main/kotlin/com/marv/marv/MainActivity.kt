package com.marv.marv

import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import android.view.MotionEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val OS_CHANNEL = "com.marv.browser/os"
        private const val NATIVE_INPUT_CHANNEL = "com.marv.browser/native_input"
    }

    private var osChannel: MethodChannel? = null
    private var initialUrl: String? = null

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
