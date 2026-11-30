package com.im7ames.periodify

import android.app.PendingIntent
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.Icon
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import androidx.wear.watchface.complications.data.SmallImage
import androidx.wear.watchface.complications.data.SmallImageComplicationData
import androidx.wear.watchface.complications.data.SmallImageType
import androidx.wear.watchface.complications.datasource.ComplicationDataTimeline
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import androidx.wear.watchface.complications.datasource.SuspendingTimelineComplicationDataSourceService
import androidx.wear.watchface.complications.datasource.TimeInterval
import androidx.wear.watchface.complications.datasource.TimelineEntry
import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.time.ZoneId

class LessonComplicationService : SuspendingTimelineComplicationDataSourceService() {
    override suspend fun onComplicationRequest(request: ComplicationRequest): ComplicationDataTimeline? {
        val type = request.complicationType
        if (type != ComplicationType.SHORT_TEXT && type != ComplicationType.SMALL_IMAGE) return null
        val zone = ZoneId.systemDefault()
        val today = LocalDate.now(zone)
        val schedule = runCatching { WatchSchedule(WatchSnapshot.read(this)) }.getOrNull()
        val todayLessons = runCatching { schedule?.lessonsOn(today).orEmpty() }.getOrDefault(emptyList())
        val tomorrow = today.plusDays(1)
        val tomorrowLessons = runCatching { schedule?.lessonsOn(tomorrow).orEmpty() }.getOrDefault(emptyList())
        val todaySlots = lessonSlots(todayLessons, today, zone)
        val tomorrowSlots = lessonSlots(tomorrowLessons, tomorrow, zone)
        val openWatch = openWatch(false)
        val homeworkCount = schedule?.homework()?.count { !it.completed } ?: 0
        val idle = if (schedule == null) {
            display(type, "—", "—", getString(R.string.lesson_complication_no_sync), openWatch)
        } else {
            display(
                type, if (homeworkCount > 99) "99+" else homeworkCount.toString(), "hw",
                resources.getQuantityString(R.plurals.lesson_complication_homework_count, homeworkCount, homeworkCount),
                openWatch(true),
            )
        }
        return ComplicationDataTimeline(
            defaultComplicationData = idle,
            timelineEntries = (todaySlots + tomorrowSlots).map { slot ->
                TimelineEntry(TimeInterval(slot.start, slot.end), display(type, slot.pair, tap = openWatch))
            },
        )
    }

    override fun getPreviewData(type: ComplicationType): ComplicationData? =
        when (type) {
            ComplicationType.SHORT_TEXT, ComplicationType.SMALL_IMAGE ->
                display(type, LessonPair("Maths", "English"))
            else -> null
        }

    private fun openWatch(homework: Boolean) = PendingIntent.getActivity(
        this,
        if (homework) 1 else 0,
        Intent(this, WatchActivity::class.java)
            .putExtra(WatchActivity.OPEN_HOMEWORK, homework)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun display(type: ComplicationType, pair: LessonPair, tap: PendingIntent? = null): ComplicationData {
        val none = getString(R.string.lesson_complication_none)
        return display(type, pair.currentCode, pair.nextCode,
            getString(
                R.string.lesson_complication_description, pair.current ?: none, pair.next ?: none,
            ), tap)
    }

    private fun display(
        type: ComplicationType, top: String, bottom: String, description: String, tap: PendingIntent?,
    ): ComplicationData {
        val accessibleDescription = PlainComplicationText.Builder(description).build()
        if (type == ComplicationType.SMALL_IMAGE) {
            val image = SmallImage.Builder(stackedLessonIcon(top, bottom), SmallImageType.ICON).build()
            return SmallImageComplicationData.Builder(image, accessibleDescription)
                .setTapAction(tap).build()
        }
        return ShortTextComplicationData.Builder(
            text = PlainComplicationText.Builder(top).build(),
            contentDescription = accessibleDescription,
        ).setTitle(PlainComplicationText.Builder(bottom).build()).setTapAction(tap).build()
    }
}

internal fun stackedLessonIcon(top: String, bottom: String): Icon {
    val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        color = Color.WHITE
        typeface = Typeface.create("sans-serif", Typeface.BOLD)
        textSize = 32f
    }
    canvas.drawText(top, 48f, 46f, paint)
    paint.typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
    paint.textSize = 25f
    paint.alpha = 196
    canvas.drawText(bottom, 48f, 74f, paint)
    val png = ByteArrayOutputStream()
    bitmap.compress(Bitmap.CompressFormat.PNG, 100, png)
    bitmap.recycle()
    val bytes = png.toByteArray()
    return Icon.createWithData(bytes, 0, bytes.size)
}
