package com.im7ames.periodify

import android.app.Activity
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.os.Bundle
import android.util.SizeF
import android.view.Gravity
import android.widget.LinearLayout
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import kotlin.math.roundToInt

class WidgetPreviewActivity : Activity() {
    private lateinit var host: AppWidgetHost

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val manager = AppWidgetManager.getInstance(this)
        host = AppWidgetHost(this, 93)
        host.deleteHost()
        host.startListening()
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(getColor(android.R.color.system_accent3_200))
        }
        setContentView(column)
        for ((provider, width, height) in listOf(
            Triple(TodayTimetableWidget::class.java, 310, 258),
            Triple(NextLessonWidget::class.java, 244, 104),
        )) {
            val id = host.allocateAppWidgetId()
            val options = Bundle().apply {
                putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, arrayListOf(SizeF(width.toFloat(), height.toFloat())))
            }
            check(manager.bindAppWidgetIdIfAllowed(id, ComponentName(this, provider), options))
            val view = host.createView(this, id, manager.getAppWidgetInfo(id))
            column.addView(view, LinearLayout.LayoutParams(dp(width), dp(height)).apply {
                bottomMargin = dp(16)
            })
        }
        TimetableWidgets.save(this, sample())
    }

    private fun sample(): String {
        val now = LocalDateTime.now()
        val day = now.toLocalDate()
        val min = day.atStartOfDay()
        val max = min.plusDays(1).minusMinutes(1)
        val clock = DateTimeFormatter.ofPattern("HH:mm")
        val bells = JSONObject()
        val lessons = JSONArray()
        val subjects = listOf("Science", "Maths", "English", "History", "Music", "Design", "Art")
        val rooms = listOf("Lab 2", "M12", "E06", "H19", "M03", "D05", "Studio")
        for ((index, subject) in subjects.withIndex()) {
            val period = "P${index + 1}"
            val start = now.plusMinutes((index - 1) * 49L - 10)
            val from = start.coerceIn(min, max.minusMinutes(1))
            val to = start.plusMinutes(43).coerceIn(from.plusMinutes(1), max)
            bells.put(period, "${from.format(clock)}-${to.format(clock)}")
            lessons.put(JSONObject().put("date", day.toString()).put("subject", subject)
                .put("period", period).put("room", rooms[index]))
        }
        return JSONObject().put("schema", 1).put("lessons", lessons).put("bells", bells).toString()
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

    override fun onDestroy() {
        host.stopListening()
        super.onDestroy()
    }
}
