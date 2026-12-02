package com.im7ames.periodify

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

class TodayTimetableWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action in setOf(TimetableWidgets.refreshAction, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_DATE_CHANGED)) {
            TimetableWidgets.refresh(context)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = TimetableWidgets.refresh(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = TimetableWidgets.refresh(context)
    override fun onDisabled(context: Context) = TimetableWidgets.refresh(context)
}

class NextLessonWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = TimetableWidgets.refresh(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = TimetableWidgets.refresh(context)
    override fun onDisabled(context: Context) = TimetableWidgets.refresh(context)
}

object TimetableWidgets {
    const val openAction = "com.im7ames.periodify.OPEN_TODAY"
    const val refreshAction = "com.im7ames.periodify.REFRESH_WIDGETS"
    private const val snapshotKey = "snapshot"

    private fun preferences(context: Context) = context.getSharedPreferences("periodify_widgets", Context.MODE_PRIVATE)

    fun save(context: Context, snapshot: String) {
        preferences(context).edit().putString(snapshotKey, snapshot).apply()
        runCatching { refresh(context) }
            .onFailure { Log.w("TimetableWidgets", "Could not refresh home screen widgets") }
    }

    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val today = manager.getAppWidgetIds(ComponentName(context, TodayTimetableWidget::class.java))
        val next = manager.getAppWidgetIds(ComponentName(context, NextLessonWidget::class.java))
        val alarm = context.getSystemService(AlarmManager::class.java)
        val refresh = PendingIntent.getBroadcast(
            context, 0, Intent(context, TodayTimetableWidget::class.java).setAction(refreshAction),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        alarm?.cancel(refresh)
        if (today.isEmpty() && next.isEmpty()) return

        val raw = preferences(context).getString(snapshotKey, null).orEmpty()
        val day = WidgetDay.read(raw)
        val launch = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java).setAction(openAction)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val launchRow = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.getActivity(
                context, 1, Intent(context, MainActivity::class.java).setAction(openAction)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
            )
        } else null
        for (id in today) manager.updateAppWidget(id, responsive(context, manager.getAppWidgetOptions(id), day, launch, launchRow, next = false))
        for (id in next) manager.updateAppWidget(id, responsive(context, manager.getAppWidgetOptions(id), day, launch, null, next = true))

        // Inexact RTC updates follow local period changes and midnight without a wake-up alarm.
        alarm?.set(AlarmManager.RTC, day.nextRefresh, refresh)
    }

    @Suppress("DEPRECATION")
    private fun responsive(
        context: Context, options: Bundle, day: WidgetDay, launch: PendingIntent,
        launchRow: PendingIntent?, next: Boolean,
    ): RemoteViews {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
            if (!sizes.isNullOrEmpty() && sizes.size <= 16) {
                return RemoteViews(sizes.associateWith { render(context, it, day, launch, launchRow, next) })
            }
        }
        val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 145).toFloat()
        val maxWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, minWidth.toInt()).toFloat()
        val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 90).toFloat()
        val maxHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, minHeight.toInt()).toFloat()
        val landscape = render(context, SizeF(maxWidth, minHeight), day, launch, launchRow, next)
        val portrait = render(context, SizeF(minWidth, maxHeight), day, launch, launchRow, next)
        return RemoteViews(landscape, portrait)
    }

    @Suppress("DEPRECATION")
    private fun render(
        context: Context, size: SizeF, day: WidgetDay, launch: PendingIntent,
        launchRow: PendingIntent?, next: Boolean,
    ): RemoteViews {
        val fontScale = context.resources.configuration.fontScale.coerceAtLeast(1f)
        val usable = size.height / fontScale
        val wide = size.width / fontScale >= 180
        val date = if (wide) day.date else day.shortDate
        val empty = when {
            !day.hasSnapshot -> R.string.widget_open_to_save
            day.lessons.isNotEmpty() -> R.string.widget_day_complete
            else -> R.string.widget_no_lessons_today
        }
        if (next || usable < 128) {
            val views = RemoteViews(context.packageName, R.layout.widget_timetable_focus)
            views.setOnClickPendingIntent(android.R.id.background, launch)
            views.setTextViewText(R.id.widget_title, context.getText(day.focusTitle))
            views.setTextViewText(R.id.widget_date, date)
            val lesson = day.focus ?: day.lessons.lastOrNull().takeUnless { next }
            if (lesson == null) {
                views.setTextViewText(R.id.widget_subject, context.getText(empty))
                views.setInt(R.id.widget_subject, "setMaxLines", 2)
                views.setViewVisibility(R.id.widget_detail, View.GONE)
                return views
            }
            if (day.focus == null) {
                views.setTextViewText(R.id.widget_title, context.getText(R.string.widget_today_lessons))
            }
            views.setTextViewText(R.id.widget_subject, lesson.subject)
            val details = listOf(lesson.time.replace('-', '–'), lesson.room).filter(String::isNotBlank)
                .ifEmpty { listOf(lesson.period) }.joinToString(" · ")
            views.setTextViewText(R.id.widget_detail, details)
            views.setViewVisibility(R.id.widget_detail, if (usable >= 63) View.VISIBLE else View.GONE)
            day.following?.takeIf { usable >= 130 }?.let { following ->
                views.setTextViewText(R.id.widget_following, context.getString(R.string.widget_following_lesson, following.subject))
                views.setViewVisibility(R.id.widget_following, View.VISIBLE)
            }
            return views
        }

        val views = RemoteViews(context.packageName, R.layout.widget_timetable)
        views.setOnClickPendingIntent(android.R.id.background, launch)
        views.setTextViewText(R.id.widget_date, date)
        if (day.lessons.isEmpty()) {
            views.setTextViewText(R.id.widget_empty, context.getText(empty))
            return views
        }
        views.setViewVisibility(R.id.widget_empty, View.GONE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && launchRow != null) {
            val items = RemoteViews.RemoteCollectionItems.Builder().setViewTypeCount(1)
            day.lessons.forEachIndexed { index, lesson ->
                val row = agendaRow(context, day, lesson, index, wide)
                row.setOnClickFillInIntent(R.id.widget_row, Intent())
                items.addItem(index.toLong(), row)
            }
            views.setRemoteAdapter(R.id.widget_agenda, items.build())
            views.setPendingIntentTemplate(R.id.widget_agenda, launchRow)
            views.setViewVisibility(R.id.widget_agenda, View.VISIBLE)
            return views
        }

        val capacity = ((usable - 65) / 44).toInt().coerceAtLeast(1)
        views.setViewVisibility(R.id.widget_rows, View.VISIBLE)
        views.removeAllViews(R.id.widget_rows)
        day.lessons.take(capacity).forEachIndexed { index, lesson ->
            val row = agendaRow(context, day, lesson, index, wide)
            row.setViewPadding(R.id.widget_row, 0, 0, 0, (4 * context.resources.displayMetrics.density).toInt())
            views.addView(R.id.widget_rows, row)
        }
        if (day.lessons.size > capacity) {
            views.setTextViewText(R.id.widget_more, context.getString(R.string.widget_more_lessons, day.lessons.size - capacity))
            views.setViewVisibility(R.id.widget_more, View.VISIBLE)
        }
        return views
    }

    private fun agendaRow(context: Context, day: WidgetDay, lesson: WidgetLesson, index: Int, wide: Boolean): RemoteViews {
        val row = RemoteViews(context.packageName, R.layout.widget_timetable_row)
        val active = lesson === day.current
        val background = when {
            active -> R.drawable.widget_lesson_current_background
            index % 2 == 0 -> R.drawable.widget_lesson_background
            else -> R.drawable.widget_lesson_alternate_background
        }
        row.setInt(R.id.widget_lesson_card, "setBackgroundResource", background)
        row.setTextViewText(R.id.widget_subject, lesson.subject)
        row.setTextViewText(R.id.widget_time, lesson.time.substringBefore('-').ifBlank { "—" })
        row.setViewVisibility(R.id.widget_time, if (wide) View.VISIBLE else View.GONE)
        row.setTextViewText(R.id.widget_room, lesson.room)
        row.setViewVisibility(R.id.widget_room, if (lesson.room.isBlank()) View.GONE else View.VISIBLE)
        val time = lesson.time.replace('-', '–')
        val description = time.ifBlank { lesson.period }
        row.setTextViewText(R.id.widget_detail, if (active) context.getString(R.string.widget_lesson_now, description) else description)
        row.setViewVisibility(R.id.widget_detail, if (description.isEmpty()) View.GONE else View.VISIBLE)
        return row
    }
}

private data class WidgetLesson(val subject: String, val room: String, val period: String, val time: String) {
    private fun minute(text: String): Int? {
        val parts = text.split(':')
        return if (parts.size == 2) parts[0].toIntOrNull()?.let { hours -> parts[1].toIntOrNull()?.let { hours * 60 + it } } else null
    }
    val start: Int? get() = minute(time.substringBefore('-'))
    val end: Int? get() = minute(time.substringAfter('-', ""))
}

private data class WidgetDay(
    val hasSnapshot: Boolean,
    val date: String,
    val shortDate: String,
    val lessons: List<WidgetLesson>,
    val current: WidgetLesson?,
    val focus: WidgetLesson?,
    val following: WidgetLesson?,
    val focusTitle: Int,
    val nextRefresh: Long,
) {
    companion object {
        fun read(raw: String): WidgetDay {
            val now = Calendar.getInstance()
            val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
            val tomorrow = (now.clone() as Calendar).apply { add(Calendar.DATE, 1); atMinute(0) }
            val date = SimpleDateFormat("EEE d MMM", Locale.getDefault()).format(now.time)
            val shortDate = SimpleDateFormat("EEE d", Locale.getDefault()).format(now.time)
            val lessons = runCatching { if (raw.isBlank()) null else lessonsOn(JSONObject(raw), now) }.getOrNull()
                ?: return WidgetDay(false, date, shortDate, emptyList(), null, null, null, R.string.widget_next, tomorrow.timeInMillis)
            val timed = lessons.sortedBy { it.start ?: Int.MAX_VALUE }
            val current = timed.firstOrNull { lesson -> lesson.start?.let { it <= minute } == true && lesson.end?.let { minute < it } == true }
            val upcoming = timed.firstOrNull { it.start?.let { start -> start > minute } == true }
            val untimed = lessons.firstOrNull { it.start == null }
            val boundary = timed.flatMap { listOfNotNull(it.start, it.end) }.filter { it > minute }.minOrNull()
            val nextRefresh = boundary?.let { (now.clone() as Calendar).apply { atMinute(it) }.timeInMillis }
                ?.takeIf { it > now.timeInMillis } ?: tomorrow.timeInMillis
            val title = when {
                current != null -> R.string.widget_in_progress
                upcoming == null && untimed != null -> R.string.widget_today_lessons
                else -> R.string.widget_next
            }
            val focus = current ?: upcoming ?: untimed
            val following = focus?.let { timed.getOrNull(timed.indexOf(it) + 1) }
            return WidgetDay(true, date, shortDate, lessons, current, focus, following, title, nextRefresh)
        }

        // Date-only arithmetic in UTC avoids daylight-saving jumps between weeks.
        private fun lessonsOn(data: JSONObject, now: Calendar): List<WidgetLesson> {
            val format = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply { timeZone = TimeZone.getTimeZone("UTC"); isLenient = false }
            val today = Calendar.getInstance(format.timeZone).apply {
                clear()
                set(now.get(Calendar.YEAR), now.get(Calendar.MONTH), now.get(Calendar.DAY_OF_MONTH))
            }
            var source = format.format(today.time)
            val monday = (today.clone() as Calendar).apply { add(Calendar.DATE, -offsetFromMonday()) }
            val weekStart = format.format(monday.time)
            val weekEnd = format.format((monday.clone() as Calendar).apply { add(Calendar.DATE, 6) }.time)
            val array = data.getJSONArray("lessons")
            val rows = (0 until array.length()).map { array.getJSONObject(it) }
            val repeat = data.optJSONObject("rotation")
            val weeks = repeat?.optInt("weeks") ?: 0
            if (weeks in 1..12 && rows.none { it.optString("date") in weekStart..weekEnd }) {
                val anchor = format.parse(repeat!!.getString("start"))
                val offset = ((monday.timeInMillis - anchor!!.time) / 604800000L).toInt()
                val index = ((offset % weeks) + weeks) % weeks
                source = format.format((monday.clone() as Calendar).apply {
                    time = anchor
                    add(Calendar.DATE, index * 7 + today.offsetFromMonday())
                }.time)
            }
            val times = data.optJSONObject("bells") ?: JSONObject()
            val names = data.optJSONObject("periodNames") ?: JSONObject()
            return rows.filter { it.optString("date") == source }.map {
                val label = it.getString("period")
                WidgetLesson(it.getString("subject"), it.optString("room"), names.optString(label, label), times.optString(label))
            }
        }

        private fun Calendar.offsetFromMonday() = (get(Calendar.DAY_OF_WEEK) + 5) % 7

        private fun Calendar.atMinute(minute: Int) {
            set(Calendar.HOUR_OF_DAY, minute / 60)
            set(Calendar.MINUTE, minute % 60)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
    }
}
