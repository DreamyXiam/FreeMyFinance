package org.freemyfinance.free_my_finance

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.Display
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.io.File
import java.util.concurrent.Executors

class PaymentAccessibilityService : AccessibilityService() {
    companion object {
        private const val WECHAT_PACKAGE = "com.tencent.mm"
        private const val ALIPAY_PACKAGE = "com.eg.android.AlipayGphone"
        private const val MAX_NODES = 800
        private const val MAX_ROOT_DEPTH = 30
        private const val CONTENT_THROTTLE_MS = 350L
        private const val DEBUG_THROTTLE_MS = 5_000L

        private val SUCCESS_MARKERS = listOf(
            "支付成功",
            "付款成功",
            "转账成功",
            "扣款成功",
            "已支付",
            "已转账",
            "已收款",
            "已收钱",
            "对方已收钱",
            "你已收款",
            "收款成功",
            "交易成功",
            "已存入零钱",
            "已存入余额",
            "转账时间",
            "收钱时间",
            "发出红包",
            "微信红包",
            "的红包",
            "红包金额",
            "扫二维码付款",
            "二维码收款",
            "商户消费",
            "账单详情",
            "交易单号",
            "商户单号",
            "支付凭证",
            "当前状态",
            "支付时间",
            "支付方式",
            "付款方式",
            "商品说明",
            "商户全称",
            "交易对方",
            "零钱明细",
            "收款方备注"
        )

        private val SIGNED_AMOUNT_REGEX = Regex("""^([+\-−])?\s*(?:¥|￥)?\s*(\d{1,7}(?:,\d{3})*\.\d{2})$""")
        private val STRICT_AMOUNT_REGEX = Regex("""([+\-−])?\s*(?:¥|￥)\s*(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)""")
        private val YUAN_AMOUNT_REGEX = Regex("""([+\-−])?\s*(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)\s*元""")

        private val UI_NOISE = setOf(
            "支付成功", "付款成功", "转账成功", "扣款成功", "已收款", "已收钱", "对方已收钱",
            "你已收款", "收款成功", "交易成功", "已存入零钱", "已存入余额", "转账时间", "收钱时间",
            "账单详情", "交易单号", "当前状态", "支付时间", "商户单号", "商品说明", "商品",
            "完成", "返回", "关闭", "微信支付", "支付宝", "查看账单", "立即查看",
            "付款方式", "收款方", "优惠", "全部", "更多", "确定", "知道了", "继续", "去看看",
            "领红包", "免费领", "立减", "余额", "积分", "金币", "摇一摇", "全部账单",
            "在此商户的交易", "对订单有疑惑", "联系收款方", "账单服务", "常见问题", "定位"
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val screenshotExecutor = Executors.newSingleThreadExecutor()
    private var flipDetector: FlipGestureDetector? = null
    private var lastForegroundPackage = ""
    private var lastScanTime = 0L
    private var lastWechatDebugTime = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        flipDetector = FlipGestureDetector(applicationContext) {
            handleFlipGesture()
        }.also { it.start() }
        AutoCaptureStore.logDebug(applicationContext, "无障碍服务已连接（支持微信/支付宝与翻转 OCR）")
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        flipDetector?.stop()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        flipDetector?.stop()
        screenshotExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun handleFlipGesture() {
        val ctx = applicationContext
        if (!AutoCaptureStore.isFlipOcrEnabled(ctx)) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            AutoCaptureStore.logDebug(ctx, "翻转识图需要 Android 11 及以上版本")
            return
        }
        val currentPkg = rootInActiveWindow?.packageName?.toString()?.takeIf { it.isNotEmpty() }
            ?: lastForegroundPackage
        val onlyPayment = AutoCaptureStore.isFlipOcrPaymentAppsOnly(ctx)
        if (onlyPayment && currentPkg != WECHAT_PACKAGE && currentPkg != ALIPAY_PACKAGE) {
            return
        }
        vibrateBrief()
        AutoCaptureStore.logDebug(ctx, "检测到翻转手势（${if (currentPkg == ALIPAY_PACKAGE) "支付宝" else "微信/当前页"}），正在截屏 OCR...")
        try {
            takeScreenshot(
                Display.DEFAULT_DISPLAY,
                screenshotExecutor,
                object : TakeScreenshotCallback {
                    override fun onSuccess(screenshot: ScreenshotResult) {
                        val buffer = screenshot.hardwareBuffer
                        val colorSpace = screenshot.colorSpace
                        val tempFile = File(ctx.cacheDir, "flip_ocr_${System.currentTimeMillis()}.jpg")
                        try {
                            val hwBitmap = Bitmap.wrapHardwareBuffer(buffer, colorSpace)
                            if (hwBitmap == null) {
                                AutoCaptureStore.logDebug(ctx, "翻转截屏失败：无法读取画面缓冲")
                                return
                            }
                            val softBitmap = hwBitmap.copy(Bitmap.Config.ARGB_8888, false)
                            hwBitmap.recycle()
                            if (softBitmap == null) {
                                AutoCaptureStore.logDebug(ctx, "翻转截屏失败：无法复制位图")
                                return
                            }
                            tempFile.outputStream().use { out ->
                                softBitmap.compress(Bitmap.CompressFormat.JPEG, 88, out)
                            }
                            softBitmap.recycle()

                            val lines = ScreenshotOcrRecognizer.recognizeLines(ctx, tempFile.absolutePath)
                            val targetPkg = if (currentPkg == ALIPAY_PACKAGE) ALIPAY_PACKAGE else WECHAT_PACKAGE
                            val matched = processTextLines(targetPkg, lines, System.currentTimeMillis(), "翻转OCR")
                            if (!matched) {
                                AutoCaptureStore.logDebug(ctx, "翻转OCR完成(${lines.size}行)，但未识别到有效账单金额")
                            }
                        } catch (exc: Exception) {
                            AutoCaptureStore.logDebug(ctx, "翻转OCR异常：${exc.message ?: exc.javaClass.simpleName}")
                        } finally {
                            buffer.close()
                            if (tempFile.exists()) tempFile.delete()
                        }
                    }

                    override fun onFailure(errorCode: Int) {
                        AutoCaptureStore.logDebug(ctx, "翻转截屏失败(errorCode=$errorCode)")
                    }
                },
            )
        } catch (exc: Exception) {
            AutoCaptureStore.logDebug(ctx, "翻转截屏调用失败：${exc.message ?: exc.javaClass.simpleName}")
        }
    }

    private fun vibrateBrief() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator?.vibrate(
                    VibrationEffect.createOneShot(55L, VibrationEffect.DEFAULT_AMPLITUDE)
                )
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v?.vibrate(VibrationEffect.createOneShot(55L, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    v?.vibrate(55L)
                }
            }
        } catch (_: Exception) {
            // Ignore vibration failures on devices without haptic support.
        }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val pkg = event.packageName?.toString() ?: return
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            lastForegroundPackage = pkg
        }
        if (pkg != WECHAT_PACKAGE && pkg != ALIPAY_PACKAGE) return
        if (!AutoCaptureStore.isEnabled(applicationContext)) return

        val type = event.eventType
        val now = System.currentTimeMillis()
        if (type != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            type != AccessibilityEvent.TYPE_WINDOWS_CHANGED
        ) {
            if (now - lastScanTime < CONTENT_THROTTLE_MS) return
        }
        lastScanTime = now

        scanAndProcess(pkg, event, now)
        // WeChat MMWebViewUI / UIPageFragmentActivity finishes rendering 600-1400ms after window switch.
        if (pkg == WECHAT_PACKAGE && type == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            mainHandler.postDelayed({ scanAndProcess(pkg, null, System.currentTimeMillis()) }, 700L)
            mainHandler.postDelayed({ scanAndProcess(pkg, null, System.currentTimeMillis()) }, 1500L)
        }
    }

    private fun scanAndProcess(pkg: String, event: AccessibilityEvent?, now: Long) {
        if (!AutoCaptureStore.isEnabled(applicationContext)) return
        val texts = linkedSetOf<String>()
        event?.text?.forEach { cs ->
            val s = cs?.toString()?.trim().orEmpty()
            if (s.isNotEmpty() && s.length <= 2000) texts.add(s)
        }
        val roots = mutableListOf<AccessibilityNodeInfo>()
        if (event != null) resolveRoot(event)?.let { roots.add(it) }
        rootInActiveWindow?.let { roots.add(it) }
        try {
            windows?.forEach { win ->
                val r = win.root
                if (r != null && r.packageName?.toString() == pkg) {
                    roots.add(r)
                }
            }
        } catch (_: Exception) {
            // Ignore window list errors on restricted OEM ROMs.
        }

        for (root in roots) {
            val rootPkg = root.packageName?.toString()
            if (rootPkg != WECHAT_PACKAGE && rootPkg != ALIPAY_PACKAGE) continue
            collectTexts(root, texts)
            if (texts.size >= MAX_NODES) break
        }

        val textList = texts.toList()
        if (textList.isEmpty()) {
            if (pkg == WECHAT_PACKAGE && now - lastWechatDebugTime > DEBUG_THROTTLE_MS) {
                lastWechatDebugTime = now
                AutoCaptureStore.logDebug(applicationContext, "微信窗口未暴露文本(可能为安全页或双开空间)")
            }
            return
        }

        processTextLines(pkg, textList, now, "无障碍")
    }

    private fun processTextLines(
        pkg: String,
        textList: List<String>,
        now: Long,
        originLabel: String,
    ): Boolean {
        val matchedMarkers = SUCCESS_MARKERS.filter { marker ->
            textList.any { node -> node.contains(marker) }
        }
        if (matchedMarkers.isEmpty()) return false

        val amountMatch = extractAmount(textList)
        if (amountMatch == null) {
            if (now - lastWechatDebugTime > DEBUG_THROTTLE_MS) {
                lastWechatDebugTime = now
                val label = if (pkg == WECHAT_PACKAGE) "微信" else "支付宝"
                AutoCaptureStore.logDebug(
                    applicationContext,
                    "${label}[$originLabel]命中(${matchedMarkers.first()})但未提取到金额(节点=${textList.size})"
                )
            }
            return false
        }

        val (sign, amount) = amountMatch
        val isOtherReceived = textList.any {
            it.contains("对方已收钱") || it.contains("待对方收款") || it.contains("发出红包")
        }
        val isSelfReceived = !isOtherReceived && (
            textList.any {
                it.contains("已存入零钱") ||
                    it.contains("已存入余额") ||
                    it.contains("已收钱") ||
                    it.contains("已收款") ||
                    it.contains("你已收款") ||
                    it.contains("收款成功") ||
                    it.contains("已退还")
            }
        )
        val isIncome = when (sign) {
            "+" -> true
            "-", "−" -> false
            else -> isSelfReceived
        }
        val merchant = extractMerchant(textList, amount)
        val paymentMethod = extractPaymentMethod(textList)
        val billTime = extractBillTime(textList, now)

        val isWechat = pkg == WECHAT_PACKAGE
        val isRedPacket = textList.any { it.contains("红包") }
        val isTransfer = textList.any { it.contains("转账") || it.contains("收钱") }
        val title = if (isWechat) "微信支付" else "支付宝通知"
        val actionWord = when {
            isRedPacket && isIncome -> "收款红包"
            isRedPacket -> "付款红包"
            isTransfer && isIncome -> "收款转账"
            isTransfer -> "付款转账"
            isIncome -> "收款"
            else -> "付款"
        }
        val methodPart = if (paymentMethod.isNotEmpty()) "（$paymentMethod）" else ""
        val merchantPart = if (merchant.isNotEmpty()) {
            if (isIncome) "收到${merchant}的" else "向${merchant}"
        } else {
            ""
        }
        val synthesized = if (isWechat) {
            "微信支付：${merchantPart}${actionWord}¥${amount}${methodPart}"
        } else {
            "支付宝：${merchantPart}${actionWord}¥${amount}${methodPart}"
        }

        val dedupeKey = "$pkg|$isIncome|$amount|$merchant|$billTime"
        val saved = AutoCaptureStore.enqueue(
            context = applicationContext,
            packageName = pkg,
            title = title,
            text = synthesized,
            postTime = now,
            dedupeKey = dedupeKey,
            billTime = billTime,
            amount = amount,
            isIncome = isIncome,
        ) ?: return true

        AutoCaptureStore.logDebug(applicationContext, "[$originLabel]已捕获：$synthesized")
        AutoCaptureNotifier.postPrompt(
            context = applicationContext,
            pkg = pkg,
            captureId = saved.optString("id"),
            preview = saved.optString("text").ifEmpty { title }
        )
        return true
    }

    override fun onInterrupt() {}

    private fun resolveRoot(event: AccessibilityEvent): AccessibilityNodeInfo? {
        val src = event.source
        if (src != null) {
            var node: AccessibilityNodeInfo = src
            var depth = 0
            while (depth < MAX_ROOT_DEPTH) {
                val parent = node.parent ?: break
                node = parent
                depth++
            }
            return node
        }
        return rootInActiveWindow
    }

    private fun collectTexts(node: AccessibilityNodeInfo, out: MutableSet<String>) {
        if (out.size >= MAX_NODES) return
        val text = node.text?.toString()?.trim()
        if (!text.isNullOrEmpty() && text.length <= 2000) {
            for (line in text.split('\n')) {
                val clean = line.trim()
                if (clean.isNotEmpty() && out.size < MAX_NODES) out.add(clean)
            }
        }
        val desc = node.contentDescription?.toString()?.trim()
        if (!desc.isNullOrEmpty() && desc.length <= 2000 && desc != text) {
            for (line in desc.split('\n')) {
                val clean = line.trim()
                if (clean.isNotEmpty() && out.size < MAX_NODES) out.add(clean)
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val pane = node.paneTitle?.toString()?.trim()
            if (!pane.isNullOrEmpty() && pane.length <= 200 && out.size < MAX_NODES) {
                out.add(pane)
            }
        }
        for (i in 0 until node.childCount) {
            if (out.size >= MAX_NODES) break
            val child = node.getChild(i) ?: continue
            collectTexts(child, out)
        }
    }

    private fun extractAmount(texts: List<String>): Pair<String, String>? {
        val candidates = mutableListOf<String>()
        candidates.addAll(texts)
        for (i in 0 until texts.size - 1) {
            candidates.add(texts[i] + texts[i + 1])
        }
        for (t in candidates) {
            val m = SIGNED_AMOUNT_REGEX.matchEntire(t)
            if (m != null) {
                val sign = m.groupValues[1]
                val amt = m.groupValues[2].replace(",", "")
                if (amt != "0.00") return sign to amt
            }
        }
        for (t in candidates) {
            val m = STRICT_AMOUNT_REGEX.find(t)
            if (m != null) {
                val sign = m.groupValues[1]
                val amt = m.groupValues[2].replace(",", "")
                if (amt != "0.00" && amt != "0") return sign to amt
            }
        }
        for (t in candidates) {
            val m = YUAN_AMOUNT_REGEX.find(t)
            if (m != null) {
                val sign = m.groupValues[1]
                val amt = m.groupValues[2].replace(",", "")
                if (amt != "0.00" && amt != "0") return sign to amt
            }
        }
        return null
    }

    private fun extractMerchant(texts: List<String>, amount: String): String {
        val merchantLabels = listOf("商户全称", "收款方全称", "收款方", "交易对方", "对方账户", "付款给", "商户简称")
        val productLabels = listOf("商品说明", "商品")

        fun cleanValue(raw: String): String =
            raw.trim().replace(Regex("""\s*[>›»]\s*$"""), "").trim()

        fun extractValueForLabels(labels: List<String>): String {
            for (i in texts.indices) {
                val t = texts[i].trim()
                for (label in labels) {
                    if (t == label && i + 1 < texts.size) {
                        val next = cleanValue(texts[i + 1])
                        if (isValidMerchant(next, amount)) return next
                    }
                    // Require an explicit separator (space / colon) so "收款方" never matches "收款方全称" -> "全称"
                    // and "商品" never matches "商品说明" -> "说明"!
                    val inlineMatch = Regex("""^${Regex.escape(label)}[：:\s]+(.+)$""").find(t)
                    if (inlineMatch != null) {
                        val inline = cleanValue(inlineMatch.groupValues[1])
                        if (isValidMerchant(inline, amount)) return inline
                    }
                }
            }
            return ""
        }

        val labeledMerchant = extractValueForLabels(merchantLabels)
        val labeledProduct = extractValueForLabels(productLabels)

        // Fallback: prominent header rows near the top (skip status bar & UI chrome).
        var headerMerchant = ""
        for (candidate in texts.take(8)) {
            val cleaned = cleanValue(candidate)
            if (isValidMerchant(cleaned, amount) &&
                !Regex("""^\d{1,2}:\d{2}""").containsMatchIn(cleaned) &&
                !cleaned.contains("账单") &&
                !cleaned.contains("支付") &&
                !cleaned.contains("保护中") &&
                !cleaned.contains("返回")
            ) {
                headerMerchant = cleaned
                break
            }
        }

        val bestMerchant = labeledMerchant.ifEmpty { headerMerchant }
        if (bestMerchant.isNotEmpty() && labeledProduct.isNotEmpty() &&
            !bestMerchant.contains(labeledProduct) && !labeledProduct.contains(bestMerchant)
        ) {
            return "$bestMerchant - $labeledProduct".take(80)
        }
        if (bestMerchant.isNotEmpty()) return bestMerchant.take(64)
        if (labeledProduct.isNotEmpty()) return labeledProduct.take(64)

        val amountIndex = texts.indexOfFirst { it.contains(amount) }
        if (amountIndex > 0) {
            for (i in (amountIndex - 1) downTo maxOf(0, amountIndex - 3)) {
                val candidate = cleanValue(texts[i])
                if (isValidMerchant(candidate, amount)) return candidate.take(64)
            }
        }
        return ""
    }

    private fun isValidMerchant(text: String, amount: String): Boolean {
        val t = text.trim()
        if (t.length < 2 || t.length > 64) return false
        if (t == "全称" || t == "说明" || t == "喜欢" || t == "小程序" || t == "保护中") return false
        if (t.contains("单号") || t.contains("投诉") || t.contains("电子回单") ||
            t.contains("电子凭证") || t.contains("扣费服务") || t.contains("收单机构") ||
            t.contains("交易服务") || t.contains("账单管理") || t.contains("支付奖励")
        ) return false
        if (text.contains(amount) || text.startsWith("¥") || text.startsWith("￥")) return false
        if (UI_NOISE.any { text == it || text.contains("优惠") || text.contains("广告") || text.contains("立减") }) {
            return false
        }
        if (Regex("""^[+\-−]?\d+(?:\.\d+)?元?$""").matches(text)) return false
        if (Regex("""^\d{4}[-/年]\d{1,2}[-/月]\d{1,2}.*""").matches(text)) return false
        if (Regex("""^\d{1,2}:\d{2}(?::\d{2})?$""").matches(text)) return false
        if (Regex("""^\d{8,}$""").matches(text)) return false
        return true
    }

    private fun extractPaymentMethod(texts: List<String>): String {
        val bankRegex = Regex("""[^\s，,。()（）]{2,14}(?:信用卡|储蓄卡|借记卡|银行卡|银行)(?:[（(]\d{4}[）)]|\s*尾号\s*\d{4})?""")
        for (t in texts) {
            val m = bankRegex.find(t)
            if (m != null) return m.value
        }
        for (t in texts) {
            for (k in listOf("花呗", "余额宝", "零钱通", "零钱")) {
                if (t.contains(k)) return k
            }
        }
        return ""
    }

    private fun extractBillTime(texts: List<String>, fallbackNow: Long): Long {
        val timeLabels = setOf("支付时间", "创建时间", "付款时间", "转账时间", "收钱时间", "交易时间", "到账时间")
        // First prioritize the node right after an explicit time label.
        for (i in texts.indices) {
            val t = texts[i]
            if (timeLabels.any { t == it || t.startsWith("$it:") || t.startsWith("$it：") }) {
                parseDateTimeMillis(t, fallbackNow)?.let { return it }
                if (i + 1 < texts.size) {
                    parseDateTimeMillis(texts[i + 1], fallbackNow)?.let { return it }
                }
            }
        }
        for (t in texts) {
            parseDateTimeMillis(t, fallbackNow)?.let { return it }
        }
        return fallbackNow
    }

    private fun parseDateTimeMillis(text: String, nowMillis: Long): Long? {
        val full = Regex("""(20\d{2})[-/年](\d{1,2})[-/月](\d{1,2})日?(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?""")
            .find(text)
        val nowCal = java.util.Calendar.getInstance().apply { timeInMillis = nowMillis }
        val maxYear = nowCal.get(java.util.Calendar.YEAR) + 1
        if (full != null) {
            val y = full.groupValues[1].toIntOrNull() ?: return null
            val m = full.groupValues[2].toIntOrNull() ?: return null
            val d = full.groupValues[3].toIntOrNull() ?: return null
            val h = full.groupValues[4].toIntOrNull() ?: 12
            val min = full.groupValues[5].toIntOrNull() ?: 0
            val sec = full.groupValues[6].toIntOrNull() ?: 0
            if (y !in 2015..maxYear || m !in 1..12 || d !in 1..31 || h !in 0..23 || min !in 0..59) {
                return null
            }
            val cal = java.util.Calendar.getInstance().apply {
                set(y, m - 1, d, h, min, sec)
                set(java.util.Calendar.MILLISECOND, 0)
            }
            return cal.timeInMillis
        }
        val short = Regex("""(?<!\d)(\d{1,2})[-月](\d{1,2})日?\s+(\d{1,2}):(\d{2})(?::(\d{2}))?""")
            .find(text)
        if (short != null) {
            val m = short.groupValues[1].toIntOrNull() ?: return null
            val d = short.groupValues[2].toIntOrNull() ?: return null
            val h = short.groupValues[3].toIntOrNull() ?: return null
            val min = short.groupValues[4].toIntOrNull() ?: return null
            val sec = short.groupValues[5].toIntOrNull() ?: 0
            if (m !in 1..12 || d !in 1..31 || h !in 0..23 || min !in 0..59) return null
            var year = nowCal.get(java.util.Calendar.YEAR)
            val cal = java.util.Calendar.getInstance().apply {
                set(year, m - 1, d, h, min, sec)
                set(java.util.Calendar.MILLISECOND, 0)
            }
            if (cal.timeInMillis > nowMillis + 86_400_000L) {
                cal.set(java.util.Calendar.YEAR, year - 1)
            }
            return cal.timeInMillis
        }
        return null
    }
}
