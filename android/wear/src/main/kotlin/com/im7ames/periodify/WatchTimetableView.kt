package com.im7ames.periodify

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.LinearLayout.LayoutParams
import android.widget.TextView
import androidx.core.graphics.ColorUtils
import kotlin.math.roundToInt

internal class WatchTimetableView(context: Context) : LinearLayout(context) {
    init {
        orientation = VERTICAL
        val inset = dp(if (resources.configuration.isScreenRound) 18 else 12)
        setPadding(inset, dp(32), inset, dp(32))
    }

    fun addHeader(date: String) {
        addView(label(date, 18f, Color.WHITE, bold = true).apply {
            gravity = Gravity.CENTER
            isAccessibilityHeading = true
            setPadding(0, dp(4), 0, dp(10))
        }, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
    }

    fun addTabs(homework: Boolean, onSelect: (Boolean) -> Unit) {
        val tabs = LinearLayout(context).apply {
            gravity = Gravity.CENTER
            for ((title, isHomework) in listOf("Timetable" to false, "Homework" to true)) {
                val selected = homework == isHomework
                addView(Button(context).apply {
                    text = title
                    textSize = 11f
                    isAllCaps = false
                    isSelected = selected
                    setPadding(0, 0, 0, 0)
                    setTextColor(if (selected) 0xFF173526.toInt() else WatchTimetableColors.mutedText)
                    background = GradientDrawable().apply {
                        cornerRadius = dp(22).toFloat()
                        setColor(if (selected) WatchTimetableColors.mint else 0xFF1A241E.toInt())
                    }
                    setOnClickListener { onSelect(isHomework) }
                }, LayoutParams(0, dp(40), 1f).apply {
                    marginStart = dp(3)
                    marginEnd = dp(3)
                })
            }
        }
        addView(tabs, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = dp(7)
        })
    }

    fun addHomework(item: WatchHomework, onOpen: () -> Unit) {
        val card = LinearLayout(context).apply {
            orientation = VERTICAL
            setPadding(dp(12), dp(9), dp(12), dp(9))
            minimumHeight = dp(48)
            background = GradientDrawable().apply {
                cornerRadius = dp(16).toFloat()
                setColor(WatchTimetableColors.background(WatchTimetableColors.mint, false))
            }
            isFocusable = true
            setOnClickListener { onOpen() }
            addView(label(item.title, 14f, Color.WHITE, bold = true))
        }
        addView(card, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = dp(5)
        })
    }

    fun addHomeworkDetails(item: WatchHomework, onBack: () -> Unit) {
        addView(Button(context).apply {
            text = "‹ Homework"
            isAllCaps = false
            setOnClickListener { onBack() }
        })
        addHeader(item.title)
        addHomeworkInfo(item)
    }

    fun addHomeworkInfo(item: WatchHomework) {
        addMessage(listOf(item.subject, item.teacher).filter(String::isNotBlank).joinToString(" · "))
        if (item.set.isNotBlank()) addMessage("Set ${item.set}")
        if (item.due.isNotBlank()) addMessage("Due ${item.due}")
        if (item.completed) addMessage("Completed")
        if (item.status.isNotBlank()) addMessage("Bromcom · ${item.status}")
        if (item.description.isNotBlank()) {
            addMessage("Instructions")
            addView(label(item.description, 13f, Color.WHITE).apply {
                setPadding(dp(4), dp(3), dp(4), dp(5))
            })
        } else if (item.descriptionOnPhone) {
            addMessage("Read the instructions in Periodify on your phone.")
        }
    }

    fun addMessage(message: String) {
        addView(label(message, 13f, WatchTimetableColors.mutedText).apply {
            gravity = Gravity.CENTER
            setPadding(dp(3), dp(5), dp(3), dp(5))
        }, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
    }

    fun addLesson(lesson: WatchLesson, status: LessonStatus, active: Boolean): View {
        val finished = status == LessonStatus.FINISHED
        val accent = WatchTimetableColors.accent(lesson.color)
        val mutedText = WatchTimetableColors.mutedText
        val row = LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(if (active) 76 else 40)
            val vertical = dp(if (active) 10 else 4)
            setPadding(dp(9), vertical, dp(9), vertical)
            background = GradientDrawable().apply {
                cornerRadius = dp(13).toFloat()
                setColor(WatchTimetableColors.background(accent, active))
                if (active) setStroke(dp(1), WatchTimetableColors.border(accent))
            }
        }
        val details = LinearLayout(context).apply {
            orientation = VERTICAL
            val subject = label(lesson.subject, if (active) 19f else 12f,
                if (finished) mutedText else Color.WHITE, bold = active)
            subject.maxLines = 2
            subject.ellipsize = TextUtils.TruncateAt.END
            addView(subject)
            val caption = listOfNotNull(
                if (active) "Now" else null,
                lesson.period.takeIf(String::isNotBlank),
            ).joinToString(" · ")
            val time = lesson.timeLabel.replace('-', '–')
            val detail = listOf(caption, time).filter(String::isNotBlank)
                .joinToString(if (active) "\n" else " · ")
            if (detail.isNotEmpty()) {
                addView(label(detail, if (active) 12f else 10f, if (finished) WatchTimetableColors.fadedText else accent).apply {
                    maxLines = 2
                    ellipsize = TextUtils.TruncateAt.END
                })
            }
        }
        row.addView(details, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
        if (lesson.room.isNotBlank()) {
            row.addView(label(lesson.room, if (active) 15f else 11f, if (finished) mutedText else accent, bold = active).apply {
                gravity = Gravity.END
                maxWidth = dp((resources.configuration.screenWidthDp * .29f).roundToInt().coerceIn(36, 76))
                maxLines = 2
                ellipsize = TextUtils.TruncateAt.END
            }, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(7)
            })
        }
        addView(row, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = dp(4)
        })
        return row
    }

    private fun label(value: String, size: Float, tint: Int, bold: Boolean = false) =
        TextView(context).apply {
            text = value
            textSize = size
            setTextColor(tint)
            if (bold) setTypeface(null, Typeface.BOLD)
        }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

}

internal object WatchTimetableColors {
    val mint = 0xFFA9DAB8.toInt()
    val mutedText = 0xFFBBC6BE.toInt()
    val fadedText = 0xFF9AA69D.toInt()
    private val surface = 0xFF161C19.toInt()
    private val lessonColor = Regex("#[0-9a-fA-F]{6}")

    fun accent(hex: String): Int =
        if (lessonColor.matches(hex)) ColorUtils.blendARGB(mint, Color.parseColor(hex), .35f) else mint

    fun background(accent: Int, active: Boolean) =
        ColorUtils.blendARGB(surface, accent, if (active) .21f else .08f)

    fun border(accent: Int) = ColorUtils.blendARGB(surface, accent, .60f)
}
