package org.freemyfinance.free_my_finance

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

object AutoCaptureStore {
    private const val PREFS_NAME = "freemyfinance_auto_capture"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_FLIP_OCR_ENABLED = "flip_ocr_enabled"
    private const val KEY_FLIP_OCR_ONLY_PAYMENT_APPS = "flip_ocr_only_payment_apps"
    private const val KEY_PENDING = "pending_items"
    private const val KEY_LOGS = "debug_logs"
    private const val KEY_SEEN = "seen_fingerprints"
    private const val MAX_ITEMS = 100
    private const val MAX_LOGS = 20
    private const val MAX_SEEN = 500
    private const val DEDUPE_WINDOW_MS = 30_000L

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    @Synchronized
    fun isEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_ENABLED, false)

    @Synchronized
    fun setEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean(KEY_ENABLED, enabled).apply()
    }

    @Synchronized
    fun isFlipOcrEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_FLIP_OCR_ENABLED, false)

    @Synchronized
    fun setFlipOcrEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean(KEY_FLIP_OCR_ENABLED, enabled).apply()
    }

    @Synchronized
    fun isFlipOcrPaymentAppsOnly(context: Context): Boolean =
        prefs(context).getBoolean(KEY_FLIP_OCR_ONLY_PAYMENT_APPS, true)

    @Synchronized
    fun setFlipOcrPaymentAppsOnly(context: Context, onlyPaymentApps: Boolean) {
        prefs(context).edit().putBoolean(KEY_FLIP_OCR_ONLY_PAYMENT_APPS, onlyPaymentApps).apply()
    }

    @Synchronized
    fun listPending(context: Context): List<Map<String, Any>> {
        val raw = prefs(context).getString(KEY_PENDING, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val items = mutableListOf<Map<String, Any>>()
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            items.add(
                mapOf(
                    "id" to obj.optString("id"),
                    "packageName" to obj.optString("packageName"),
                    "title" to obj.optString("title"),
                    "text" to obj.optString("text"),
                    "postTime" to obj.optLong("billTime", obj.optLong("postTime"))
                )
            )
        }
        return items
    }

    @Synchronized
    fun enqueue(
        context: Context,
        packageName: String,
        title: String,
        text: String,
        postTime: Long,
        dedupeKey: String = "",
        billTime: Long = postTime,
        amount: String = "",
        isIncome: Boolean? = null,
    ): JSONObject? {
        val raw = prefs(context).getString(KEY_PENDING, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val normalizedAmount = amount.trim().replace(",", "").ifEmpty {
            Regex("""(?:¥|￥)\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?)""")
                .find("$title $text")
                ?.groupValues
                ?.getOrNull(1)
                ?.replace(",", "")
                .orEmpty()
        }
        val semanticTime = if (billTime > 0L) billTime else postTime
        val minuteBucket = semanticTime / 60_000L
        val effectiveKey = dedupeKey.ifEmpty { "$packageName|$title|$text" }
        // Persistent deduplication for explicit bill fingerprints (same merchant + amount + billTime).
        if (dedupeKey.isNotEmpty() && isSeenFingerprint(context, effectiveKey)) {
            return null
        }
        // Persistent semantic deduplication across instant capture and flip OCR (+/- 1 minute bucket).
        if (normalizedAmount.isNotEmpty()) {
            val incTag = isIncome?.toString() ?: "any"
            for (offset in -1L..1L) {
                if (isSeenFingerprint(context, "SEM|$packageName|$incTag|$normalizedAmount|${minuteBucket + offset}")) {
                    return null
                }
                if (isIncome != null && isSeenFingerprint(context, "SEM|$packageName|any|$normalizedAmount|${minuteBucket + offset}")) {
                    return null
                }
            }
        }
        for (i in 0 until array.length()) {
            val existing = array.optJSONObject(i) ?: continue
            val existingKey = existing.optString("dedupeKey").ifEmpty {
                "${existing.optString("packageName")}|${existing.optString("title")}|${existing.optString("text")}"
            }
            val withinWindow = kotlin.math.abs(postTime - existing.optLong("postTime")) <= DEDUPE_WINDOW_MS
            if (existingKey == effectiveKey && withinWindow) return null

            // Semantic match: same app, same amount, same direction (when known) within 2 minutes.
            if (normalizedAmount.isNotEmpty() &&
                existing.optString("packageName") == packageName &&
                existing.optString("amount") == normalizedAmount
            ) {
                val existingInc = existing.optString("isIncome")
                val sameDirection = isIncome == null || existingInc.isEmpty() || existingInc == isIncome.toString()
                val existingBillTime = existing.optLong("billTime", existing.optLong("postTime"))
                val closeBillTime = kotlin.math.abs(semanticTime - existingBillTime) <= 120_000L
                val closePostTime = kotlin.math.abs(postTime - existing.optLong("postTime")) <= 120_000L
                if (sameDirection && (closeBillTime || closePostTime)) {
                    return null
                }
            }
        }

        val semKey = if (normalizedAmount.isNotEmpty()) {
            val incTag = isIncome?.toString() ?: "any"
            "SEM|$packageName|$incTag|$normalizedAmount|$minuteBucket"
        } else {
            ""
        }
        val item = JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("packageName", packageName)
            put("title", title)
            put("text", text)
            put("postTime", postTime)
            put("billTime", billTime)
            put("amount", normalizedAmount)
            put("isIncome", isIncome?.toString() ?: "")
            put("dedupeKey", effectiveKey)
            put("semKey", semKey)
        }

        val next = JSONArray()
        next.put(item)
        val keepCount = minOf(array.length(), MAX_ITEMS - 1)
        for (i in 0 until keepCount) {
            next.put(array.get(i))
        }
        prefs(context).edit().putString(KEY_PENDING, next.toString()).apply()
        if (dedupeKey.isNotEmpty()) {
            recordSeenFingerprint(context, effectiveKey)
        }
        if (semKey.isNotEmpty()) {
            recordSeenFingerprint(context, semKey)
        }
        return item
    }

    @Synchronized
    private fun isSeenFingerprint(context: Context, key: String): Boolean {
        val raw = prefs(context).getString(KEY_SEEN, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            return false
        }
        for (i in 0 until array.length()) {
            if (array.optString(i) == key) return true
        }
        return false
    }

    @Synchronized
    private fun recordSeenFingerprint(context: Context, key: String) {
        val raw = prefs(context).getString(KEY_SEEN, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val next = JSONArray()
        next.put(key)
        val keep = minOf(array.length(), MAX_SEEN - 1)
        for (i in 0 until keep) {
            val existing = array.optString(i)
            if (existing.isNotEmpty() && existing != key) next.put(existing)
        }
        prefs(context).edit().putString(KEY_SEEN, next.toString()).apply()
    }

    @Synchronized
    private fun removeSeenFingerprints(context: Context, keys: Set<String>) {
        if (keys.isEmpty()) return
        val raw = prefs(context).getString(KEY_SEEN, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            return
        }
        val next = JSONArray()
        for (i in 0 until array.length()) {
            val existing = array.optString(i)
            if (existing.isNotEmpty() && existing !in keys) next.put(existing)
        }
        prefs(context).edit().putString(KEY_SEEN, next.toString()).apply()
    }

    @Synchronized
    fun remove(context: Context, id: String, forgetFingerprint: Boolean = false) {
        val raw = prefs(context).getString(KEY_PENDING, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val next = JSONArray()
        val forgotten = mutableSetOf<String>()
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            if (obj.optString("id") != id) {
                next.put(obj)
            } else if (forgetFingerprint) {
                val dk = obj.optString("dedupeKey")
                val sk = obj.optString("semKey")
                if (dk.isNotEmpty()) forgotten.add(dk)
                if (sk.isNotEmpty()) forgotten.add(sk)
            }
        }
        prefs(context).edit().putString(KEY_PENDING, next.toString()).apply()
        if (forgetFingerprint && forgotten.isNotEmpty()) {
            removeSeenFingerprints(context, forgotten)
        }
    }

    @Synchronized
    fun clear(context: Context) {
        val raw = prefs(context).getString(KEY_PENDING, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val forgotten = mutableSetOf<String>()
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val dk = obj.optString("dedupeKey")
            val sk = obj.optString("semKey")
            if (dk.isNotEmpty()) forgotten.add(dk)
            if (sk.isNotEmpty()) forgotten.add(sk)
        }
        prefs(context).edit().putString(KEY_PENDING, "[]").apply()
        if (forgotten.isNotEmpty()) {
            removeSeenFingerprints(context, forgotten)
        }
    }

    @Synchronized
    fun logDebug(context: Context, message: String) {
        val raw = prefs(context).getString(KEY_LOGS, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val cal = java.util.Calendar.getInstance()
        val ts = String.format(
            "%02d:%02d:%02d",
            cal.get(java.util.Calendar.HOUR_OF_DAY),
            cal.get(java.util.Calendar.MINUTE),
            cal.get(java.util.Calendar.SECOND)
        )
        val next = JSONArray()
        next.put("[$ts] $message")
        val keep = minOf(array.length(), MAX_LOGS - 1)
        for (i in 0 until keep) {
            next.put(array.get(i))
        }
        prefs(context).edit().putString(KEY_LOGS, next.toString()).apply()
    }

    @Synchronized
    fun listDebugLogs(context: Context): List<String> {
        val raw = prefs(context).getString(KEY_LOGS, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        return List(array.length()) { i -> array.optString(i) }.filter { it.isNotEmpty() }
    }
}

class PaymentNotificationService : NotificationListenerService() {
    companion object {
        private const val WECHAT_PACKAGE = "com.tencent.mm"
        private const val ALIPAY_PACKAGE = "com.eg.android.AlipayGphone"
        private const val CHANNEL_ID = "auto_capture_channel"
        private const val NOTIFICATION_ID = 702

        private val AMOUNT_REGEX = Regex("""(?:¥|￥|RMB|CNY)\s*\d+(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:,\d{3})*(?:\.\d{1,2})?\s*元""")
        private val PAYMENT_KEYWORDS = listOf(
            "支付", "付款", "消费", "收款", "扣款", "到账", "支出", "收入", "转账", "退款", "红包", "花呗", "余额宝", "零钱", "账单", "交易"
        )
        private val IGNORE_KEYWORDS = listOf(
            "领红包", "优惠券", "立减金", "签到", "蚂蚁森林", "庄园", "抽奖", "邀请好友", "广告"
        )
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg != WECHAT_PACKAGE && pkg != ALIPAY_PACKAGE) return
        if (!AutoCaptureStore.isEnabled(applicationContext)) return

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0 ||
            (notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) {
            return
        }

        val extras = notification.extras
        val title = extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val parts = linkedSetOf<String>()
        fun addPart(v: CharSequence?) {
            val s = v?.toString()?.trim().orEmpty()
            if (s.isNotEmpty()) parts.add(s)
        }
        addPart(extras?.getCharSequence(Notification.EXTRA_BIG_TEXT))
        addPart(extras?.getCharSequence(Notification.EXTRA_TEXT))
        addPart(extras?.getCharSequence(Notification.EXTRA_SUB_TEXT))
        addPart(extras?.getCharSequence(Notification.EXTRA_SUMMARY_TEXT))
        extras?.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.forEach { addPart(it) }
        addPart(notification.tickerText)
        val text = parts.joinToString("\n")
        if (title.isEmpty() && text.isEmpty()) return

        val combined = "$title\n$text"
        if (IGNORE_KEYWORDS.any { combined.contains(it) }) return
        if (!AMOUNT_REGEX.containsMatchIn(combined)) return
        if (PAYMENT_KEYWORDS.none { combined.contains(it) }) return

        val saved = AutoCaptureStore.enqueue(
            context = applicationContext,
            packageName = pkg,
            title = title,
            text = text,
            postTime = sbn.postTime
        ) ?: return

        AutoCaptureNotifier.postPrompt(
            context = applicationContext,
            pkg = pkg,
            captureId = saved.optString("id"),
            preview = saved.optString("text").ifEmpty { title }
        )
    }
}

object AutoCaptureNotifier {
    private const val WECHAT_PACKAGE = "com.tencent.mm"
    private const val CHANNEL_ID = "auto_capture_popup_channel"
    private const val LEGACY_CHANNEL_ID = "auto_capture_channel"
    const val NOTIFICATION_ID = 702
    const val EXTRA_ACTION = "auto_capture_action"
    const val EXTRA_CAPTURE_ID = "auto_capture_id"
    const val ACTION_OPEN = "open"
    const val ACTION_EDIT = "edit"
    const val ACTION_CONFIRM = "confirm"

    fun cancel(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        manager?.cancel(NOTIFICATION_ID)
    }

    fun postPrompt(context: Context, pkg: String, captureId: String, preview: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            return
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)
            } catch (_: Exception) {
                // Ignore if legacy channel doesn't exist.
            }
            val channel = NotificationChannel(
                CHANNEL_ID,
                "自动记账弹窗提醒",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "检测到微信或支付宝支付时以横幅弹窗提醒确认入账"
                enableVibration(true)
                vibrationPattern = longArrayOf(0L, 120L, 80L, 120L)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setShowBadge(true)
            }
            manager.createNotificationChannel(channel)
        }

        fun buildActionIntent(action: String, requestCode: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(EXTRA_ACTION, action)
                putExtra(EXTRA_CAPTURE_ID, captureId)
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        val openIntent = buildActionIntent(ACTION_OPEN, NOTIFICATION_ID)
        val editIntent = buildActionIntent(ACTION_EDIT, NOTIFICATION_ID + 1)
        val confirmIntent = buildActionIntent(ACTION_CONFIRM, NOTIFICATION_ID + 2)

        val sourceLabel = if (pkg == WECHAT_PACKAGE) "微信" else "支付宝"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }

        @Suppress("DEPRECATION")
        val notification = builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("检测到$sourceLabel 账单")
            .setContentText(preview)
            .setStyle(Notification.BigTextStyle().bigText(preview))
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setTicker("检测到$sourceLabel 账单：$preview")
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .setOnlyAlertOnce(false)
            .setAutoCancel(true)
            .setContentIntent(openIntent)
            .addAction(0, "编辑详情", editIntent)
            .addAction(0, "直接记账", confirmIntent)
            .build()

        // Cancel first so Flyme/Android reliably re-triggers the heads-up banner.
        manager.cancel(NOTIFICATION_ID)
        manager.notify(NOTIFICATION_ID, notification)
    }
}
