package org.freemyfinance.free_my_finance

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.app.DownloadManager
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Bundle
import android.os.Build
import android.os.Environment
import android.net.Uri
import android.provider.Settings
import android.util.Base64
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val iconChannel = "org.freemyfinance.free_my_finance/app_icons"
    private val downloadChannel = "org.freemyfinance.free_my_finance/update_download"
    private val autoCaptureChannel = "org.freemyfinance.free_my_finance/auto_capture"
    private val homeWidgetChannelName = "org.freemyfinance.free_my_finance/home_widget"
    private var autoCaptureMethodChannel: MethodChannel? = null
    private var homeWidgetMethodChannel: MethodChannel? = null
    private var pendingNotificationAction: Map<String, String>? = null
    private var pendingSharedImagePath: String? = null
    private var pendingWidgetAction: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighRefreshRate()
        captureNotificationIntent(intent)
        captureSharedImageIntent(intent)
        captureWidgetIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureNotificationIntent(intent)
        captureSharedImageIntent(intent)
        captureWidgetIntent(intent)
    }

    private fun captureWidgetIntent(intent: Intent?) {
        val action = intent?.getStringExtra(FinanceSummaryWidgetProvider.EXTRA_WIDGET_ACTION) ?: return
        intent.removeExtra(FinanceSummaryWidgetProvider.EXTRA_WIDGET_ACTION)
        val normalized = action.trim().lowercase()
        if (normalized.isEmpty()) return
        val channel = homeWidgetMethodChannel
        if (channel != null) {
            runOnUiThread { channel.invokeMethod("onWidgetAction", normalized) }
        } else {
            pendingWidgetAction = normalized
        }
    }

    private fun captureSharedImageIntent(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND) return
        if (intent.type?.startsWith("image/") != true) return
        @Suppress("DEPRECATION")
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        } ?: return
        intent.action = null
        Thread {
            try {
                val outFile = File(cacheDir, "shared_screenshot_${System.currentTimeMillis()}.img")
                contentResolver.openInputStream(uri)?.use { input ->
                    outFile.outputStream().use { output ->
                        val buffer = ByteArray(16 * 1024)
                        var total = 0L
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            total += read
                            if (total > 15 * 1024 * 1024) {
                                outFile.delete()
                                return@Thread
                            }
                            output.write(buffer, 0, read)
                        }
                    }
                } ?: return@Thread
                val path = outFile.absolutePath
                val channel = autoCaptureMethodChannel
                if (channel != null) {
                    runOnUiThread { channel.invokeMethod("onSharedImage", path) }
                } else {
                    pendingSharedImagePath = path
                }
            } catch (_: Exception) {
                // Ignore unreadable shared images.
            }
        }.start()
    }

    private fun captureNotificationIntent(intent: Intent?) {
        val action = intent?.getStringExtra(AutoCaptureNotifier.EXTRA_ACTION) ?: return
        val captureId = intent.getStringExtra(AutoCaptureNotifier.EXTRA_CAPTURE_ID).orEmpty()
        intent.removeExtra(AutoCaptureNotifier.EXTRA_ACTION)
        intent.removeExtra(AutoCaptureNotifier.EXTRA_CAPTURE_ID)
        AutoCaptureNotifier.cancel(applicationContext)
        val payload = mapOf("action" to action, "id" to captureId)
        val channel = autoCaptureMethodChannel
        if (channel != null) {
            runOnUiThread { channel.invokeMethod("onNotificationAction", payload) }
        } else {
            pendingNotificationAction = payload
        }
    }

    override fun onResume() {
        super.onResume()
        window.decorView.post { requestHighRefreshRate() }
    }

    private fun requestHighRefreshRate() {
        val activeDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        }
        val highest = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            activeDisplay?.supportedModes?.maxOfOrNull { it.refreshRate } ?: 60f
        } else {
            60f
        }
        window.attributes = window.attributes.apply { preferredRefreshRate = minOf(144f, highest) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadChannel).setMethodCallHandler { call, result ->
            try {
                val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                when (call.method) {
                    "start" -> {
                        val url = call.argument<String>("url") ?: throw IllegalArgumentException("Missing URL")
                        val version = call.argument<String>("version") ?: throw IllegalArgumentException("Missing version")
                        val uri = Uri.parse(url)
                        if (uri.scheme != "https" || uri.host.isNullOrBlank() ||
                            !uri.path.orEmpty().lowercase().endsWith(".apk") ||
                            !Regex("\\d+\\.\\d+\\.\\d+").matches(version)) {
                            throw IllegalArgumentException("Invalid HTTPS APK URL")
                        }
                        val request = DownloadManager.Request(uri)
                            .setTitle("FreeMyFinance $version")
                            .setDescription("正在下载应用更新")
                            .setMimeType("application/vnd.android.package-archive")
                            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                            .setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS,
                                "FreeMyFinance-v$version-${System.currentTimeMillis()}.apk")
                        result.success(manager.enqueue(request))
                    }
                    "status" -> {
                        val id = call.argument<Number>("id")?.toLong()
                            ?: throw IllegalArgumentException("Missing download ID")
                        manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
                            if (!cursor.moveToFirst()) throw IllegalArgumentException("Download not found")
                            val status = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                            val state = when (status) {
                                DownloadManager.STATUS_SUCCESSFUL -> "success"
                                DownloadManager.STATUS_FAILED -> "failed"
                                else -> "running"
                            }
                            result.success(mapOf(
                                "state" to state,
                                "downloaded" to cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)),
                                "total" to cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                            ))
                        }
                    }
                    "open" -> {
                        val id = call.argument<Number>("id")?.toLong()
                            ?: throw IllegalArgumentException("Missing download ID")
                        Thread {
                            try {
                                manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
                                    if (!cursor.moveToFirst() ||
                                        cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)) != DownloadManager.STATUS_SUCCESSFUL) {
                                        throw IllegalArgumentException("Download incomplete")
                                    }
                                    val localUriText = cursor.getString(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_LOCAL_URI))
                                        ?: throw IllegalArgumentException("Download path missing")
                                    val localUri = Uri.parse(localUriText)
                                    val file = File(localUri.path ?: throw IllegalArgumentException("Download path missing")).canonicalFile
                                    val directory = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)?.canonicalFile
                                        ?: throw IllegalArgumentException("Download directory missing")
                                    if (!file.path.startsWith(directory.path + File.separator) || file.length() < 1048576) {
                                        throw SecurityException("Downloaded APK is invalid")
                                    }
                                    val magic = ByteArray(4)
                                    if (file.inputStream().use { it.read(magic) } != 4 ||
                                        !magic.contentEquals(byteArrayOf(0x50, 0x4b, 0x03, 0x04))) {
                                        throw SecurityException("Downloaded file is not an APK")
                                    }
                                    @Suppress("DEPRECATION")
                                    val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
                                        else PackageManager.GET_SIGNATURES
                                    @Suppress("DEPRECATION")
                                    val archive = packageManager.getPackageArchiveInfo(file.path, flags)
                                        ?: throw SecurityException("APK package unreadable")
                                    @Suppress("DEPRECATION")
                                    val installed = packageManager.getPackageInfo(packageName, flags)
                                    if (archive.packageName != packageName) throw SecurityException("APK package mismatch")
                                    @Suppress("DEPRECATION")
                                    val newSigners = if (Build.VERSION.SDK_INT >= 28) archive.signingInfo?.apkContentsSigners
                                        else archive.signatures
                                    @Suppress("DEPRECATION")
                                    val currentSigners = if (Build.VERSION.SDK_INT >= 28) installed.signingInfo?.apkContentsSigners
                                        else installed.signatures
                                    if (newSigners.isNullOrEmpty() || currentSigners.isNullOrEmpty() ||
                                        newSigners.size != currentSigners.size ||
                                        newSigners.any { candidate -> currentSigners.none { it.toByteArray().contentEquals(candidate.toByteArray()) } }) {
                                        throw SecurityException("APK signing certificate mismatch")
                                    }
                                    @Suppress("DEPRECATION")
                                    val newCode = if (Build.VERSION.SDK_INT >= 28) archive.longVersionCode else archive.versionCode.toLong()
                                    @Suppress("DEPRECATION")
                                    val currentCode = if (Build.VERSION.SDK_INT >= 28) installed.longVersionCode else installed.versionCode.toLong()
                                    if (newCode <= currentCode) throw SecurityException("APK version is not newer")
                                }
                                val uri = manager.getUriForDownloadedFile(id)
                                    ?: throw IllegalArgumentException("Download incomplete")
                                runOnUiThread {
                                    try {
                                        val intent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                                            data = uri
                                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        }
                                        startActivity(intent)
                                        result.success(null)
                                    } catch (error: Exception) {
                                        result.error("UPDATE_DOWNLOAD_ERROR", error.message ?: "Unable to open installer", null)
                                    }
                                }
                            } catch (error: SecurityException) {
                                runOnUiThread {
                                    result.error("UPDATE_VERIFY_ERROR", error.message ?: "APK verification failed", null)
                                }
                            } catch (error: Exception) {
                                runOnUiThread {
                                    result.error("UPDATE_DOWNLOAD_ERROR", error.message ?: "Unable to download update", null)
                                }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("UPDATE_DOWNLOAD_ERROR", error.message ?: "Unable to download update", null)
            }
        }
        homeWidgetMethodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            homeWidgetChannelName
        ).also { ch ->
            ch.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "updateSnapshot" -> {
                            @Suppress("UNCHECKED_CAST")
                            val data = call.arguments as? Map<String, Any?> ?: emptyMap()
                            FinanceSummaryWidgetProvider.saveAndUpdate(applicationContext, data)
                            result.success(null)
                        }
                        "consumeLaunchAction" -> {
                            val action = pendingWidgetAction
                            pendingWidgetAction = null
                            result.success(action)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("HOME_WIDGET_ERROR", error.message ?: "Unable to update widget", null)
                }
            }
        }
        autoCaptureMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, autoCaptureChannel).also { ch ->
            ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isPermissionGranted" -> {
                        val enabledListeners = Settings.Secure.getString(
                            contentResolver,
                            "enabled_notification_listeners"
                        ).orEmpty()
                        val component = ComponentName(this, PaymentNotificationService::class.java)
                        val granted = enabledListeners.split(":").any { entry ->
                            entry == component.flattenToString() || entry == component.flattenToShortString()
                        }
                        result.success(granted)
                    }
                    "openNotificationListenerSettings" -> {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(null)
                    }
                    "isAccessibilityGranted" -> {
                        val enabledServices = Settings.Secure.getString(
                            contentResolver,
                            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                        ).orEmpty()
                        val component = ComponentName(this, PaymentAccessibilityService::class.java)
                        val granted = enabledServices.split(":").any { entry ->
                            entry.equals(component.flattenToString(), ignoreCase = true) ||
                                entry.equals(component.flattenToShortString(), ignoreCase = true)
                        }
                        result.success(granted)
                    }
                    "openAccessibilitySettings" -> {
                        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(null)
                    }
                    "isPostNotificationGranted" -> {
                        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                        } else {
                            true
                        }
                        result.success(granted)
                    }
                    "requestPostNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 703)
                        }
                        result.success(null)
                    }
                    "openBatteryOptimizationSettings" -> {
                        val intent = try {
                            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                        } catch (_: Exception) {
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null)
                            )
                        }.apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(null)
                    }
                    "isEnabled" -> result.success(AutoCaptureStore.isEnabled(applicationContext))
                    "setEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        AutoCaptureStore.setEnabled(applicationContext, enabled)
                        result.success(null)
                    }
                    "isFlipOcrSupported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                    "isFlipOcrEnabled" -> result.success(AutoCaptureStore.isFlipOcrEnabled(applicationContext))
                    "setFlipOcrEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        AutoCaptureStore.setFlipOcrEnabled(applicationContext, enabled)
                        result.success(null)
                    }
                    "isFlipOcrPaymentAppsOnly" -> result.success(AutoCaptureStore.isFlipOcrPaymentAppsOnly(applicationContext))
                    "setFlipOcrPaymentAppsOnly" -> {
                        val only = call.argument<Boolean>("onlyPaymentApps") ?: true
                        AutoCaptureStore.setFlipOcrPaymentAppsOnly(applicationContext, only)
                        result.success(null)
                    }
                    "getPendingCaptures" -> result.success(AutoCaptureStore.listPending(applicationContext))
                    "removePendingCapture" -> {
                        val id = call.argument<String>("id") ?: throw IllegalArgumentException("Missing capture ID")
                        val forgetFingerprint = call.argument<Boolean>("forgetFingerprint") ?: false
                        AutoCaptureStore.remove(applicationContext, id, forgetFingerprint = forgetFingerprint)
                        result.success(null)
                    }
                    "clearPendingCaptures" -> {
                        AutoCaptureStore.clear(applicationContext)
                        result.success(null)
                    }
                    "getDebugLogs" -> result.success(AutoCaptureStore.listDebugLogs(applicationContext))
                    "consumePendingAction" -> {
                        val action = pendingNotificationAction
                        pendingNotificationAction = null
                        result.success(action)
                    }
                    "consumeSharedImage" -> {
                        val path = pendingSharedImagePath
                        pendingSharedImagePath = null
                        result.success(path)
                    }
                    "ocrImage" -> {
                        val path = call.argument<String>("path")
                            ?: throw IllegalArgumentException("Missing image path")
                        Thread {
                            try {
                                val lines = ScreenshotOcrRecognizer.recognizeLines(applicationContext, path)
                                runOnUiThread { result.success(lines) }
                            } catch (error: Exception) {
                                runOnUiThread {
                                    result.error("OCR_ERROR", error.message ?: "Unable to recognize image", null)
                                }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("AUTO_CAPTURE_ERROR", error.message ?: "Unable to manage auto capture", null)
            }
        }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, iconChannel).setMethodCallHandler { call, result ->
            Thread {
                try {
                    when (call.method) {
                        "listApps" -> {
                            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                            @Suppress("DEPRECATION")
                            val apps = packageManager.queryIntentActivities(intent, 0)
                                .map { mapOf("name" to it.loadLabel(packageManager).toString(), "packageName" to it.activityInfo.packageName) }
                                .distinctBy { it["packageName"] }
                                .sortedBy { it["name"]?.lowercase() }
                            runOnUiThread { result.success(apps) }
                        }
                        "loadIcon" -> {
                            val packageName = call.argument<String>("packageName") ?: throw IllegalArgumentException("Missing package name")
                            val drawable = packageManager.getApplicationIcon(packageName)
                            val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
                            val canvas = Canvas(bitmap)
                            drawable.setBounds(0, 0, 96, 96)
                            drawable.draw(canvas)
                            val stream = ByteArrayOutputStream()
                            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                            bitmap.recycle()
                            val encoded = Base64.encodeToString(stream.toByteArray(), Base64.NO_WRAP)
                            runOnUiThread { result.success(encoded) }
                        }
                        "getLauncherIcon" -> {
                            val active = (1..4).firstOrNull { idx ->
                                val comp = ComponentName(packageName, "$packageName.LauncherIcon$idx")
                                val state = packageManager.getComponentEnabledSetting(comp)
                                if (idx == 1) {
                                    state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                                        state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                                } else {
                                    state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                                }
                            } ?: 1
                            runOnUiThread { result.success(active) }
                        }
                        "setLauncherIcon" -> {
                            val target = call.argument<Number>("index")?.toInt()
                                ?: throw IllegalArgumentException("Missing icon index")
                            if (target !in 1..4) throw IllegalArgumentException("Invalid icon index")
                            for (idx in 1..4) {
                                val comp = ComponentName(packageName, "$packageName.LauncherIcon$idx")
                                val newState = if (idx == target) {
                                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                                } else {
                                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                                }
                                packageManager.setComponentEnabledSetting(
                                    comp,
                                    newState,
                                    PackageManager.DONT_KILL_APP
                                )
                            }
                            runOnUiThread { result.success(target) }
                        }
                        else -> runOnUiThread { result.notImplemented() }
                    }
                } catch (error: Exception) {
                    runOnUiThread { result.error("APP_ICON_ERROR", error.message ?: "Unable to read app icon", null) }
                }
            }.start()
        }
    }
}
