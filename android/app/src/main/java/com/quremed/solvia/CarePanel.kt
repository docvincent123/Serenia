package com.quremed.solvia

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.*
import android.graphics.drawable.*
import android.view.Gravity
import android.view.View
import android.widget.*
import java.text.SimpleDateFormat
import java.util.*

/** Native phone/tablet panels. The demo never creates a session, clinical record or job. */
internal class CarePanel(private val ctx: Context) {
    private val navy = Color.rgb(17, 39, 75)
    private val blue = Color.rgb(29, 87, 209)
    private val muted = Color.rgb(75, 96, 125)
    private val pale = Color.rgb(235, 242, 255)
    private val white = Color.WHITE
    private fun dp(x: Int) = MobileUi.dp(ctx, x)
    private fun box() = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    private fun LinearLayout.pad(n: Int) = apply { setPadding(dp(n), dp(n), dp(n), dp(n)) }
    private fun LinearLayout.gap(n: Int = 12) = addView(Space(ctx), 1, dp(n))
    private fun LinearLayout.line(text: String, size: Int = 14, color: Int = muted, strong: Boolean = false) =
        MobileUi.label(ctx, text, size.toFloat(), strong).also {
            it.setTextColor(color)
            it.setPadding(0, dp(3), 0, dp(4))
            addView(it)
        }
    private fun LinearLayout.action(label: String, primary: Boolean = false, onClick: () -> Unit): Button {
        val b = MobileUi.button(ctx, label, primary, action = onClick)
        b.setTextColor(if (primary) white else blue)
        b.background = RippleDrawable(ColorStateList.valueOf(0x224B82EC),
            MobileUi.surface(ctx, if (primary) blue else pale, 15), null)
        addView(b)
        return b
    }
    private fun LinearLayout.panel(dark: Boolean = false, block: LinearLayout.() -> Unit) {
        val inner = box().pad(18)
        inner.background = if (dark) GradientDrawable(GradientDrawable.Orientation.TL_BR,
            intArrayOf(navy,Color.rgb(29,70,149))).apply { cornerRadius = dp(22).toFloat() }
        else MobileUi.surface(ctx, white, 22)
        inner.block()
        addView(inner, -1, -2)
        gap()
    }
    private fun LinearLayout.metrics(vararg values: Pair<String, String>) {
        val row = LinearLayout(ctx)
        values.forEach { (label, value) ->
            val col = box()
            col.line(value, 21, white, true)
            col.line(label, 12, pale)
            row.addView(col, LinearLayout.LayoutParams(0,-2,1f))
        }
        addView(row)
    }
    private fun LinearLayout.pulse() {
        addView(object : View(ctx) {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.rgb(110,222,245); strokeWidth = dp(2).toFloat()
                style = Paint.Style.STROKE; strokeJoin = Paint.Join.ROUND
            }
            val wave = Path()
            override fun onSizeChanged(w: Int,h: Int,oldw: Int,oldh: Int) {
                wave.reset()
                val y = h * .55f
                val x = w * .65f
                wave.moveTo(0f,y)
                wave.lineTo(x-h,y)
                wave.cubicTo(x-.85f*h,y,x-.8f*h,y-.38f*h,x-.65f*h,y)
                wave.lineTo(x-.28f*h,y)
                wave.lineTo(x-.17f*h,y+.17f*h)
                wave.lineTo(x,h*.07f)
                wave.lineTo(x+.17f*h,h*.91f)
                wave.lineTo(x+.31f*h,y)
                wave.lineTo(x+.62f*h,y)
                wave.cubicTo(x+.94f*h,y-.4f*h,x+h,y,x+h*1.3f,y)
                wave.lineTo(w.toFloat(),y)
            }
            override fun onDraw(canvas: Canvas) = canvas.drawPath(wave,paint)
        }, -1, dp(43))
    }
    private fun page() = box().apply {
        setBackgroundColor(Color.rgb(240,245,252))
        val inset = maxOf(dp(16), (ctx.resources.displayMetrics.widthPixels - dp(600))/2)
        setPadding(inset,dp(20),inset,dp(32))
    }
    fun welcome(openFile: () -> Unit, demo: () -> Unit) = page().apply {
        panel(true) {
            addView(ImageView(ctx).apply { setImageResource(R.drawable.solvia_icon) }, dp(56), dp(56))
            gap(8)
            line("Lemvori Care", 30, white, true)
            line("Кабінет психолога", 16, pale)
            pulse()
        }
        panel {
            line("Підключення до центру", 20, navy, true)
            line("Виберіть файл .solvia, який надав адміністратор. Для локального сервера підключіться до Wi-Fi центру.")
            gap()
            action("Відкрити файл підключення", true, openFile)
            action("Спробувати демозміну", false, demo)
        }
        line("LemvoriLab   /   Android   ·   "+BuildConfig.VERSION_NAME,12).gravity = Gravity.CENTER
    }

    fun diagnostics(data: TransferView, demo: Boolean, tls: Boolean, status: String, queue: String,
                    check: (() -> Unit)?, showQueue: (() -> Unit)?, back: () -> Unit) = page().apply {
        val sum = data.total
        line(if (demo) "ДЕМО   /   УМОВНІ ДАНІ" else "LEMVORI CARE   /   SYNC",12,blue,true)
        line("Стан зв’язку",26,navy,true)
        gap(8)
        panel(true) {
            line(status,17,white,true)
            if (!demo) line(if(tls) "HTTPS  ·  TLS" else "HTTP  ·  без шифрування",14,pale)
            pulse()
            metrics("Запити" to sum.attempts.toString(), "Відповіді" to sum.replies.toString(),
                "Помилки" to sum.failures.toString())
            gap(8)
            line("Отримано  "+amount(sum.rx)+"    /    Надіслано  "+amount(sum.tx),13,pale)
            data.lastMs?.let { line("Останній запит  ·  $it мс",13,pale) }
            data.lastSuccess?.let { line("Успішна відповідь  ·  "+SimpleDateFormat("dd.MM HH:mm:ss",Locale.ROOT).format(Date(it)),13,pale) }
            data.lastError?.let { line("Остання помилка  ·  $it",13,pale) }
        }
        panel {
            line("Черга передавання",18,navy,true)
            line(queue)
            gap(8)
            if (check != null) action("Перевірити сервер",true,check)
            if (showQueue != null) action("Перейти до черги",false,showQueue)
            if (demo) action("Назад до демозміни",true,back)
        }
        panel {
            line("За модулями",19,navy,true)
            line("Відповіді / запити   ·   помилки",13)
            val peak = data.rows.values.maxOfOrNull { it.rx + it.tx }?.coerceAtLeast(1) ?: 1
            for ((channel, row) in data.rows.entries.sortedByDescending { it.value.rx + it.value.tx }) {
                gap(10)
                line(channel.title,16,navy,true)
                line("${row.replies} / ${row.attempts}   ·   помилок ${row.failures}",13)
                val bar = ProgressBar(ctx, null, android.R.attr.progressBarStyleHorizontal).apply {
                    max = 1000
                    progress = ((row.rx + row.tx) * 1000 / peak).toInt()
                    progressTintList = ColorStateList.valueOf(blue)
                    progressBackgroundTintList = ColorStateList.valueOf(pale)
                }
                addView(bar,-1,dp(9))
                line("↓ "+amount(row.rx)+"      ↑ "+amount(row.tx),14,blue,true)
            }
            if(data.rows.isEmpty()) line("Завершених запитів поки немає.")
        }
        line(if (demo) "Приклад статистики. Зв’язку із сервером немає."
            else "Знімок із запуску процесу для цього сервера. Враховано прочитані й надіслані тіла запитів та відповідей API без заголовків і завантажень APK. Довжина смуг показує обсяг даних відносно найбільшого модуля.",13)
        gap()
        action("Назад",false,back)
    }

    class Demo {
        val stages = intArrayOf(0,0,2)
        var connected = true
        var waiting = 0
        fun advance(i: Int) {
            if (stages[i] == 2) return
            stages[i]++
            if (!connected && stages[i] == 2) waiting++
        }
        fun toggle() {
            connected = !connected
            if(connected) waiting = 0
        }
        fun sample() = TransferView(mapOf(
            Channel.VISITS to Totals(12,12,0,53832,460),
            Channel.NOTES to Totals(4,4,0,2208,14790),
            Channel.SYNC to if(connected) Totals(6,6,0,4120,1250) else Totals(7,6,1,4120,1250)
        ),if(connected) 42 else 6000,null,if(connected) null else "Збій мережі")
    }
    fun demo(state: Demo, refresh: () -> Unit, details: () -> Unit, exit: () -> Unit) = page().apply {
        line("ДЕМО   /   БЕЗ СЕРВЕРА",12,blue,true)
        line("Моя зміна",26,navy,true)
        line("Вигадані прийоми. Зміни зникнуть після виходу.")
        gap(8)
        panel(true) {
            line(if(state.connected) "●  Зв’язок імітовано" else "○  Імітація офлайн",16,white,true)
            val complete = state.stages.count { it == 2 }
            metrics("Активні" to (3-complete).toString(), "Архів" to complete.toString(), "У черзі" to state.waiting.toString())
        }
        action(if(state.connected) "Імітувати втрату Wi-Fi" else "Відновити Wi-Fi у демо") { state.toggle(); refresh() }
        action("Стан зв’язку",false,details)
        val names = listOf("09:00   ·   Індивідуальна", "10:30   ·   Повторна", "08:00   ·   Первинна")
        for (i in state.stages.indices.sortedBy { state.stages[it] == 2 }) {
            panel {
                val stage = state.stages[i]
                line(names[i],15,blue,true)
                line("Демо-пацієнт 0${i+1}",18,navy,true)
                line(listOf("Пацієнт прибув", "Триває консультація", "Завершено  ·  архів")[stage])
                if(stage < 2) {
                    gap(6)
                    action(if(stage == 0) "Розпочати" else "Завершити прийом",true) { state.advance(i); refresh() }
                }
            }
        }
        action("Вийти з демозміни",false,exit)
    }
}
