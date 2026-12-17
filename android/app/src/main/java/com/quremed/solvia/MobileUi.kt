package com.quremed.solvia

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.view.Gravity
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView

/** One native visual language for the psychologist's phone workspace. */
object MobileUi {
    val background = Color.rgb(248,249,250)
    val ink = Color.rgb(24,29,32)
    val muted = Color.rgb(77,86,93)
    val accent = Color.rgb(31,78,75)
    val onAccent = Color.WHITE
    val soft = Color.rgb(232,241,239)
    val border = Color.rgb(222,226,230)
    val panel = Color.WHITE
    val buttonInk = ink
    fun textScale(context: Context) = when(context.getSharedPreferences("solvia_settings", 0).getInt("text_size", 0)) { 1 -> 1.12f; 2 -> 1.25f; else -> 1f }
    fun dp(context: Context, n: Int) = (n * context.resources.displayMetrics.density).toInt()
    fun surface(context: Context, color: Int = panel, radius: Int = 10, outlined: Boolean = false) = GradientDrawable().apply {
        setColor(color); cornerRadius = dp(context, radius).toFloat()
        if(outlined) setStroke(dp(context, 1), border)
    }
    fun button(context: Context, label: String, primary: Boolean = false, selected: Boolean = false, action: () -> Unit): Button = Button(context).apply {
        text = label; isAllCaps = false; textSize = 15f * textScale(context); gravity = Gravity.CENTER
        typeface = Typeface.create("sans-serif-medium",Typeface.NORMAL)
        setTextColor(if(primary) onAccent else if(selected) accent else buttonInk)
        minHeight = dp(context, 52); minimumHeight = dp(context, 52); minWidth = 0; minimumWidth = 0
        setPadding(dp(context, 14), dp(context, 9), dp(context, 14), dp(context, 9))
        backgroundTintList = null; stateListAnimator = null; elevation = 0f
        background = RippleDrawable(ColorStateList.valueOf(Color.argb(28,25,102,93)),
            surface(context, if(primary) accent else if(selected) soft else panel, 8, !primary && !selected), null)
        layoutParams = LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(context, 8) }
        setOnClickListener { action() }
    }
    fun card(context: Context): LinearLayout = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL; setPadding(dp(context, 16), dp(context, 14), dp(context, 16), dp(context, 14))
        background = surface(context, outlined = true)
        layoutParams = LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(context, 10) }
    }
    fun label(context: Context, value: String, size: Float = 14f, bold: Boolean = false): TextView = TextView(context).apply {
        text = value; textSize = size * textScale(context); setTextColor(ink); setPadding(0, dp(context, 5), 0, dp(context, 7))
        typeface = Typeface.create("sans-serif",if(bold) Typeface.BOLD else Typeface.NORMAL)
    }
    fun input(field: EditText) {
        field.setSelectAllOnFocus(field.context.getSharedPreferences("solvia_settings", 0).getBoolean("select_all", false))
        field.typeface=Typeface.create("sans-serif",Typeface.NORMAL);field.setTextColor(ink); field.setHintTextColor(muted); field.textSize = 16f * textScale(field.context)
        field.minHeight = dp(field.context, 50)
        field.setPadding(dp(field.context, 12), dp(field.context, 11), dp(field.context, 12), dp(field.context, 11))
        field.background = surface(field.context, panel, 8, true)
        field.layoutParams = LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(field.context, 10) }
    }
}
