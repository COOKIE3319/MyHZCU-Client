package app.myhzcu.my_hzcu

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

@SuppressLint("MissingPermission")
class DormLockBleBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val METHOD_CHANNEL = "app.myhzcu.my_hzcu/dorm_lock_ble"
        const val NOTIFY_CHANNEL = "app.myhzcu.my_hzcu/dorm_lock_ble_notify"
        const val REQ_BLE_PERMISSIONS = 4012
        private val CCCD_UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val btAdapter: BluetoothAdapter? by lazy {
        (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
    }

    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermResult: MethodChannel.Result? = null

    private var scanner: BluetoothLeScanner? = null
    private var scanCallback: ScanCallback? = null
    private var pendingScanResult: MethodChannel.Result? = null
    private var scanTimeoutRunnable: Runnable? = null

    private var gatt: BluetoothGatt? = null
    private var writeChar: BluetoothGattCharacteristic? = null
    private var pendingConnectResult: MethodChannel.Result? = null
    private var connectTimeoutRunnable: Runnable? = null
    private var pendingDiscoverResult: MethodChannel.Result? = null
    private var pendingWriteResult: MethodChannel.Result? = null

    private var pendingSvcUuid = ""
    private var pendingWriteUuid = ""
    private var pendingReadUuid = ""

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, NOTIFY_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                eventSink = events
            }

            override fun onCancel(arguments: Any?) {
                eventSink = null
            }
        })
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ensurePermissions" -> handleEnsurePermissions(result)
            "scan" -> {
                val targetId = call.argument<String>("targetId") ?: ""
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 12_000L)
                    .coerceIn(3_000L, 30_000L)
                handleScan(targetId, timeoutMs, result)
            }
            "connect" -> {
                val address = call.argument<String>("address") ?: ""
                handleConnect(address, result)
            }
            "discoverSubscribe" -> {
                val svc = call.argument<String>("serviceUuid") ?: ""
                val wr = call.argument<String>("writeUuid") ?: ""
                val rd = call.argument<String>("readUuid") ?: ""
                handleDiscoverSubscribe(svc, wr, rd, result)
            }
            "write" -> {
                val hex = call.argument<String>("hex") ?: ""
                handleWrite(hex, result)
            }
            "disconnect" -> {
                stopScanInternal(cancelPending = true)
                disconnectGatt(cancelPending = true)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQ_BLE_PERMISSIONS) {
            return false
        }
        val pending = pendingPermResult ?: return true
        pendingPermResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        mainHandler.post { pending.success(granted) }
        return true
    }

    private fun requiredPermissions(): List<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            listOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            )
        } else {
            listOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun handleEnsurePermissions(result: MethodChannel.Result) {
        val adapter = btAdapter
        if (adapter == null) {
            result.error("NO_BLUETOOTH", "此设备不支持蓝牙", null)
            return
        }
        val missing = requiredPermissions().filter {
            ContextCompat.checkSelfPermission(activity, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            result.success(true)
            return
        }
        pendingPermResult?.success(false)
        pendingPermResult = result
        ActivityCompat.requestPermissions(activity, missing.toTypedArray(), REQ_BLE_PERMISSIONS)
    }

    private fun handleScan(targetId: String, timeoutMs: Long, result: MethodChannel.Result) {
        val adapter = btAdapter
        if (adapter == null) {
            result.error("NO_BLUETOOTH", "此设备不支持蓝牙", null)
            return
        }
        if (!adapter.isEnabled) {
            result.error("BLUETOOTH_OFF", "请先打开手机蓝牙", null)
            return
        }
        val bleScanner = adapter.bluetoothLeScanner
        if (bleScanner == null) {
            result.error("NO_SCANNER", "蓝牙扫描器不可用，请确认蓝牙已开启", null)
            return
        }

        stopScanInternal(cancelPending = true)
        scanner = bleScanner
        pendingScanResult = result
        val expected = normalizeName(targetId)

        val cb = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, scanResult: ScanResult) {
                val rawName = scanResult.device?.name
                    ?: scanResult.scanRecord?.deviceName
                    ?: return
                if (normalizeName(rawName) == expected) {
                    val pending = pendingScanResult ?: return
                    pendingScanResult = null
                    stopScanInternal()
                    mainHandler.post {
                        pending.success(
                            mapOf(
                                "address" to scanResult.device.address,
                                "name" to rawName,
                            ),
                        )
                    }
                }
            }

            override fun onScanFailed(errorCode: Int) {
                val pending = pendingScanResult ?: return
                pendingScanResult = null
                stopScanInternal()
                mainHandler.post {
                    pending.error("SCAN_FAILED", "蓝牙扫描失败（错误码 $errorCode）", null)
                }
            }
        }
        scanCallback = cb

        try {
            bleScanner.startScan(
                null,
                ScanSettings.Builder()
                    .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
                    .build(),
                cb,
            )
        } catch (e: SecurityException) {
            pendingScanResult = null
            stopScanInternal()
            result.error("PERMISSION_DENIED", "缺少蓝牙扫描权限", null)
            return
        } catch (e: Exception) {
            pendingScanResult = null
            stopScanInternal()
            result.error("SCAN_ERROR", e.message ?: "启动蓝牙扫描失败", null)
            return
        }

        val timeout = Runnable {
            val pending = pendingScanResult ?: return@Runnable
            pendingScanResult = null
            stopScanInternal()
            pending.error("SCAN_TIMEOUT", "未找到门锁，请靠近门锁后重试", null)
        }
        scanTimeoutRunnable = timeout
        mainHandler.postDelayed(timeout, timeoutMs)
    }

    private fun stopScanInternal(cancelPending: Boolean = false) {
        scanTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        scanTimeoutRunnable = null
        val cb = scanCallback
        scanCallback = null
        if (cb != null) {
            try {
                scanner?.stopScan(cb)
            } catch (_: Exception) {
            }
        }
        if (cancelPending) {
            val pending = pendingScanResult
            pendingScanResult = null
            if (pending != null) {
                mainHandler.post {
                    pending.error("CANCELLED", "已取消开锁", null)
                }
            }
        }
    }

    private fun handleConnect(address: String, result: MethodChannel.Result) {
        val adapter = btAdapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BLUETOOTH_OFF", "请先打开手机蓝牙", null)
            return
        }
        disconnectGatt()
        val device = try {
            adapter.getRemoteDevice(address)
        } catch (_: Exception) {
            result.error("INVALID_ADDRESS", "无效的蓝牙设备地址", null)
            return
        }

        pendingConnectResult = result
        val timeout = Runnable {
            val pending = pendingConnectResult ?: return@Runnable
            pendingConnectResult = null
            disconnectGatt()
            pending.error("CONNECT_TIMEOUT", "门锁连接超时，请重试", null)
        }
        connectTimeoutRunnable = timeout
        mainHandler.postDelayed(timeout, 10_000L)

        try {
            gatt = device.connectGatt(activity, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
        } catch (e: SecurityException) {
            clearConnectTimeout()
            pendingConnectResult = null
            result.error("PERMISSION_DENIED", "缺少蓝牙连接权限", null)
        }
    }

    private fun clearConnectTimeout() {
        connectTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        connectTimeoutRunnable = null
    }

    private fun handleDiscoverSubscribe(
        serviceUuid: String,
        writeUuid: String,
        readUuid: String,
        result: MethodChannel.Result,
    ) {
        val g = gatt
        if (g == null) {
            result.error("NOT_CONNECTED", "门锁未连接", null)
            return
        }
        pendingSvcUuid = serviceUuid
        pendingWriteUuid = writeUuid
        pendingReadUuid = readUuid
        pendingDiscoverResult = result
        if (!g.discoverServices()) {
            pendingDiscoverResult = null
            result.error("DISCOVER_FAILED", "启动服务发现失败", null)
        }
    }

    private fun handleWrite(hex: String, result: MethodChannel.Result) {
        val g = gatt
        val ch = writeChar
        if (g == null || ch == null) {
            result.error("NOT_READY", "门锁蓝牙通道未就绪", null)
            return
        }
        val bytes = hexToBytes(hex)
        pendingWriteResult = result
        val initiated = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            g.writeCharacteristic(
                ch,
                bytes,
                BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE,
            ) == android.bluetooth.BluetoothStatusCodes.SUCCESS
        } else {
            @Suppress("DEPRECATION")
            ch.value = bytes
            ch.writeType = BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
            @Suppress("DEPRECATION")
            g.writeCharacteristic(ch)
        }
        if (!initiated) {
            pendingWriteResult = null
            result.error("WRITE_FAILED", "发送蓝牙指令失败", null)
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            clearConnectTimeout()
            val pending = pendingConnectResult
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                pendingConnectResult = null
                if (pending != null) {
                    mainHandler.post { pending.success(null) }
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                pendingConnectResult = null
                try {
                    g.close()
                } catch (_: Exception) {
                }
                if (gatt === g) {
                    gatt = null
                    writeChar = null
                }
                if (pending != null) {
                    mainHandler.post {
                        pending.error("CONNECT_FAILED", "门锁连接失败（status=$status）", null)
                    }
                }
            }
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            val pending = pendingDiscoverResult ?: return
            pendingDiscoverResult = null
            if (status != BluetoothGatt.GATT_SUCCESS) {
                mainHandler.post { pending.error("DISCOVER_FAILED", "服务发现失败", null) }
                return
            }
            val svc = g.getService(UUID.fromString(pendingSvcUuid))
            if (svc == null) {
                mainHandler.post { pending.error("SERVICE_NOT_FOUND", "未找到兼容门锁服务", null) }
                return
            }
            val wr = svc.getCharacteristic(UUID.fromString(pendingWriteUuid))
            val rd = svc.getCharacteristic(UUID.fromString(pendingReadUuid))
            if (wr == null || rd == null) {
                mainHandler.post { pending.error("CHAR_NOT_FOUND", "未找到门锁读写特征", null) }
                return
            }
            writeChar = wr
            g.setCharacteristicNotification(rd, true)
            rd.getDescriptor(CCCD_UUID)?.let { desc ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    g.writeDescriptor(desc, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                } else {
                    @Suppress("DEPRECATION")
                    desc.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    @Suppress("DEPRECATION")
                    g.writeDescriptor(desc)
                }
            }
            mainHandler.post { pending.success(null) }
        }

        override fun onCharacteristicWrite(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int,
        ) {
            val pending = pendingWriteResult ?: return
            pendingWriteResult = null
            mainHandler.post {
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    pending.success(null)
                } else {
                    pending.error("WRITE_FAILED", "指令写入失败（status=$status）", null)
                }
            }
        }

        @Deprecated("Deprecated in API 33")
        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
        ) {
            emitNotify(characteristic.value)
        }

        override fun onCharacteristicChanged(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
        ) {
            emitNotify(value)
        }
    }

    private fun emitNotify(bytes: ByteArray?) {
        if (bytes == null || bytes.isEmpty()) return
        val hex = bytes.joinToString("") { "%02x".format(it) }
        mainHandler.post { eventSink?.success(hex) }
    }

    private fun disconnectGatt(cancelPending: Boolean = false) {
        clearConnectTimeout()
        val pendingConnect = pendingConnectResult
        val pendingDiscover = pendingDiscoverResult
        val pendingWrite = pendingWriteResult
        pendingConnectResult = null
        pendingDiscoverResult = null
        pendingWriteResult = null
        if (cancelPending) {
            mainHandler.post {
                pendingConnect?.error("CANCELLED", "已取消开锁", null)
                pendingDiscover?.error("CANCELLED", "已取消开锁", null)
                pendingWrite?.error("CANCELLED", "已取消开锁", null)
            }
        }
        writeChar = null
        val g = gatt
        gatt = null
        if (g != null) {
            try {
                g.disconnect()
            } catch (_: Exception) {
            }
            try {
                g.close()
            } catch (_: Exception) {
            }
        }
    }

    fun cleanup() {
        stopScanInternal(cancelPending = true)
        disconnectGatt(cancelPending = true)
    }

    private fun normalizeName(raw: String): String =
        raw.trim().uppercase()
            .replace("BLDLOCK", "BLELOCK")
            .replace("CLELOCK", "BLELOCK")

    private fun hexToBytes(hex: String): ByteArray {
        val len = hex.length / 2
        val out = ByteArray(len)
        for (i in 0 until len) {
            out[i] = hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
        return out
    }
}
