package app.articlereader

import android.content.Context
import android.net.ConnectivityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.charset.Charset

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "articlereader/update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "metered" -> {
                        val net = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                        result.success(net.isActiveNetworkMetered)
                    }
                    "install" -> {
                        val path = call.argument<String>("path")
                        if (path == null) result.error("ARGS", "path is required", null)
                        else ApkInstaller(this).install(File(path), result)
                    }
                    else -> result.notImplemented()
                }
            }
        // Dart has no EUC-KR codec. The JDK does, so decode legacy TXT files here.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "articlereader/charset")
            .setMethodCallHandler { call, result ->
                if (call.method != "decode") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val charset = call.argument<String>("charset")
                if (bytes == null || charset == null) {
                    result.error("ARGS", "bytes and charset are required", null)
                    return@setMethodCallHandler
                }
                try {
                    result.success(String(bytes, Charset.forName(charset)))
                } catch (e: Exception) {
                    result.error("DECODE", e.message, null)
                }
            }
    }
}
