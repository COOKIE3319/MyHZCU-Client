package app.myhzcu.my_hzcu

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var dormLockBleBridge: DormLockBleBridge? = null
    private var imagePickerBridge: ImagePickerBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.myhzcu.my_hzcu/schedule_widget",
        ).setMethodCallHandler { call, result ->
            if (call.method == "updateScheduleWidget") {
                val itemsJson = call.argument<String>("itemsJson") ?: "[]"
                ScheduleWidgetProvider.saveAndRefresh(this, itemsJson)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }

        val bleBridge = DormLockBleBridge(this)
        bleBridge.register(flutterEngine.dartExecutor.binaryMessenger)
        dormLockBleBridge = bleBridge

        val pickerBridge = ImagePickerBridge(this)
        pickerBridge.register(flutterEngine.dartExecutor.binaryMessenger)
        imagePickerBridge = pickerBridge
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (dormLockBleBridge?.onRequestPermissionsResult(requestCode, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (imagePickerBridge?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        dormLockBleBridge?.cleanup()
        super.onDestroy()
    }
}
