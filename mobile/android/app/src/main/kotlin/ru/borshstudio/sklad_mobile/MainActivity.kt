package ru.borshstudio.sklad_mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sklad_mobile/operator")
            .setMethodCallHandler { call, result ->
                if (call.method != "dial") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val phone = call.arguments as? String
                if (phone == null || !Regex("""\+?\d{3,15}""").matches(phone)) {
                    result.error("invalid_number", null, null)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", phone, null)))
                    result.success(null)
                } catch (_: ActivityNotFoundException) {
                    result.error("dialer_unavailable", null, null)
                }
            }
    }
}
