package com.myrestaurant.device

import android.Manifest
import android.bluetooth.BluetoothManager
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

open class RestaurantActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.myrestaurant/printer").setMethodCallHandler { call, result ->
            when (call.method) {
                "paired" -> {
                    if (Build.VERSION.SDK_INT >= 31 && checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
                        if (pending != null) { result.error("busy", "Permission request in progress", null); return@setMethodCallHandler }
                        pending = result
                        requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), 48)
                    } else listDevices(result)
                }
                "print" -> {
                    val address = call.argument<String>("address")
                    val bytes = call.argument<ByteArray>("bytes")
                    Thread {
                        try {
                            val adapter = getSystemService(BluetoothManager::class.java).adapter ?: error("Bluetooth unavailable")
                            val device = adapter.bondedDevices.firstOrNull { it.address == address } ?: error("Pair the printer in Android settings")
                            requireNotNull(bytes)
                            device.createRfcommSocketToServiceRecord(UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")).use { socket ->
                                socket.connect()
                                socket.outputStream.write(bytes)
                                socket.outputStream.flush()
                            }
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) { runOnUiThread { result.error("printer", e.message, null) } }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }
    private fun listDevices(result: MethodChannel.Result) {
        try {
            val adapter = getSystemService(BluetoothManager::class.java).adapter ?: error("Bluetooth unavailable")
            check(adapter.isEnabled) { "Enable Bluetooth first" }
            result.success(adapter.bondedDevices.map { mapOf("name" to (it.name ?: it.address), "address" to it.address) })
        } catch (e: Exception) { result.error("bluetooth", e.message, null) }
    }
    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 48) {
            val result = pending ?: return
            pending = null
            if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) listDevices(result)
            else result.error("permission", "Nearby devices permission is required to print", null)
        }
    }
}

