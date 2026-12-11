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
    private const val KEY_PENDING = "pending_items"
    private const val MAX_ITEMS = 100
    private const val DEDUPE_WINDOW_MS = 15_000L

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
                    "postTime" to obj.optLong("postTime")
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
        postTime: Long
    ): JSONObject? {
        val raw = prefs(context).getString(KEY_PENDING, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        for (i in 0 until array.length()) {
            val existing = array.optJSONObject(i) ?: continue
            val sameContent = existing.optString("packageName") == packageName &&
                existing.optString("title") == title &&
                existing.optString("text") == text
            val withinWindow = kotlin.math.abs(postTime - existing.optLong("postTime")) <= DEDUPE_WINDOW_MS
            if (sameContent && withinWindow) return null
        }

        val item = JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("packageName", packageName)
            put("title", title)
            put("text", text)
            put("postTime", postTime)
        }

        val next = JSONArray()
        next.put(item)
        val keepCount = minOf(array.length(), MAX_ITEMS - 1)
        for (i in 0 until keepCount) {
            next.put(array.get(i))
        }
        prefs(context).edit().putString(KEY_PENDING, next.toString()).apply()
        return item
    }

    @Synchronized
    fun remove(context: Context, id: String) {
        val raw = prefs(context).getString(KEY_PENDING, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
        val next = JSONArray()
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            if (obj.optString("id") != id) next.put(obj)
        }
        prefs(context).edit().putString(KEY_PENDING, next.toString()).apply()
    }

    @Synchronized
    fun clear(context: Context) {
        prefs(context).edit().putString(KEY_PENDING, "[]").apply()
    }
}

class PaymentNotificationService : NotificationListenerService() {
    companion object {
        private const val WECHAT_PACKAGE = "com.tencent.mm"
        private const val ALIPAY_PACKAGE = "com.eg.android.AlipayGphone"
        private const val CHANNEL_ID = "auto_capture_channel"
        private const val NOTIFICATION_ID = 702

        private val AMOUNT_REGEX = Regex("""(?:¥|￥|RMB|CNY)?\s*\d+(?:,\d{3})*(?:\.\d{1,2})?""")
        private val PAYMENT_KEYWORDS = listOf(
            "支付", "付款", "消费", "收款", "扣款", "到账", "支出", "收入", "转账", "退款", "花呗", "余额宝", "零钱"
        )
        private val WECHAT_PAY_MARKERS = listOf(
            "微信支付", "微信收款", "收款助手", "服务通知", "支付凭证", "零钱", "收款到账"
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

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val shortText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val text = if (bigText.isNotEmpty()) bigText else shortText
        if (title.isEmpty() && text.isEmpty()) return

        val combined = "$title $text"
        if (IGNORE_KEYWORDS.any { combined.contains(it) }) return
        if (!AMOUNT_REGEX.containsMatchIn(combined)) return
        if (PAYMENT_KEYWORDS.none { combined.contains(it) }) return
        if (pkg == WECHAT_PACKAGE && WECHAT_PAY_MARKERS.none { combined.contains(it) }) return

        val saved = AutoCaptureStore.enqueue(
            context = applicationContext,
            packageName = pkg,
            title = title,
            text = text,
            postTime = sbn.postTime
        ) ?: return

        postPromptNotification(pkg, saved.optString("text").ifEmpty { title })
    }

    private fun postPromptNotification(pkg: String, preview: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            return
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "自动记账捕获",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "检测到微信或支付宝支付通知时提醒确认入账"
            }
            manager.createNotificationChannel(channel)
        }

        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("open_auto_capture", true)
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            NOTIFICATION_ID,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val sourceLabel = if (pkg == WECHAT_PACKAGE) "微信" else "支付宝"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("检测到$sourceLabel 账单，点击确认入账")
            .setContentText(preview)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()

        manager.notify(NOTIFICATION_ID, notification)
    }
}
