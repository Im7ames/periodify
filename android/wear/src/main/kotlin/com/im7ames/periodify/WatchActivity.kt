package com.im7ames.periodify

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.content.SharedPreferences
import android.content.Intent
import android.graphics.Color
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.widget.Button
import android.widget.ScrollView
import com.google.android.gms.wearable.*
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.concurrent.Executors

class WatchActivity : Activity(), SharedPreferences.OnSharedPreferenceChangeListener {
    companion object {
        const val OPEN_HOMEWORK = "com.im7ames.periodify.OPEN_HOMEWORK"
    }
    private val preferences by lazy { WatchSnapshot.preferences(this) }
    private val handler = Handler(Looper.getMainLooper())
    private val updates = Executors.newSingleThreadExecutor()
    private var availableUpdate: WearUpdate? = null
    private var updateMessage: String? = null
    private var installing = false
    private lateinit var timetable: WatchTimetableView
    private lateinit var scroll: ScrollView
    private var rotaryRemainder = 0f
    private val rotaryScrollFactor by lazy { ViewConfiguration.get(this).scaledVerticalScrollFactor }
    private var lastContent: TimetableContent? = null
    private var homeworkTab = false
    private var selectedHomework: WatchHomework? = null
    private var lastHomework: List<WatchHomework>? = null
    private var homeworkDialog: AlertDialog? = null

    private data class TimetableContent(
        val dateLabel: String,
        val rows: List<Pair<WatchLesson, LessonStatus>>,
        val savedDate: String?,
        val message: String?,
        val updateLabel: String?,
        val installing: Boolean,
    )

    private val tick = object : Runnable { override fun run() { render(); handler.postDelayed(this, 30000) } }
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        homeworkTab = intent.getBooleanExtra(OPEN_HOMEWORK, false)
        timetable = WatchTimetableView(this)
        scroll = ScrollView(this).apply {
            id = R.id.watch_timetable_scroll
            setBackgroundColor(Color.BLACK)
            isVerticalScrollBarEnabled = true
            addView(timetable)
        }
        setContentView(scroll)
        render()
        @Suppress("DEPRECATION")
        val installed = packageManager.getPackageInfo(packageName, 0).versionName.orEmpty()
        updates.execute {
            val offer = runCatching { WearUpdates.check(installed) }.getOrNull()
            runOnUiThread {
                if (!isDestroyed && offer != null) {
                    availableUpdate = offer
                    render()
                }
            }
        }
        Wearable.getDataClient(this).dataItems.addOnSuccessListener { items ->
            try { for (item in items) if (item.uri.path == "/periodify/snapshot") {
                val raw = DataMapItem.fromDataItem(item).dataMap.getString("snapshot") ?: ""
                WatchSnapshot.save(this, raw)
            }} finally { items.release() }
        }
    }
    override fun onResume() { super.onResume(); preferences.registerOnSharedPreferenceChangeListener(this); handler.post(tick) }
    override fun onPause() { handler.removeCallbacks(tick); preferences.unregisterOnSharedPreferenceChangeListener(this); super.onPause() }
    override fun onDestroy() {
        homeworkDialog?.dismiss()
        updates.shutdownNow()
        super.onDestroy()
    }
    override fun onSharedPreferenceChanged(p: SharedPreferences?, key: String?) { runOnUiThread { render() } }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.hasExtra(OPEN_HOMEWORK)) selectTab(intent.getBooleanExtra(OPEN_HOMEWORK, false))
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (event.actionMasked != MotionEvent.ACTION_SCROLL ||
            !event.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)
        ) {
            return super.dispatchGenericMotionEvent(event)
        }
        val delta = -event.getAxisValue(MotionEvent.AXIS_SCROLL) * rotaryScrollFactor
        if (delta == 0f) return super.dispatchGenericMotionEvent(event)
        val pixels = rotaryRemainder + delta
        val wholePixels = pixels.toInt()
        rotaryRemainder = pixels - wholePixels
        if (wholePixels != 0) scroll.scrollBy(0, wholePixels)
        return true
    }

    private fun install(update: WearUpdate) {
        installing = true
        updateMessage = "Verifying download…"
        render()
        updates.execute {
            val packageFile = runCatching { WearUpdates.download(update, cacheDir) }.getOrNull()
            runOnUiThread {
                if (isDestroyed) return@runOnUiThread
                updateMessage = when {
                    packageFile == null -> "Download failed. Try again."
                    else -> try {
                        if (UpdateInstaller.offer(this, packageFile)) "Follow the installer prompts."
                        else "Allow installation and try again."
                    } catch (_: Exception) {
                        "Install the Wear OS APK from GitHub using your phone."
                    }
                }
                installing = false
                render()
            }
        }
    }

    private fun render() {
        val now = LocalDateTime.now()
        val raw = WatchSnapshot.read(this)
        val update = availableUpdate
        val schedule = runCatching { WatchSchedule(raw) }.getOrNull()
        if (homeworkTab) {
            val items = schedule?.homework().orEmpty()
            if (items == lastHomework) return
            lastHomework = items
            timetable.removeAllViews()
            val item = selectedHomework?.let { selected ->
                items.firstOrNull {
                    it.title == selected.title && it.subject == selected.subject &&
                        it.teacher == selected.teacher && it.due == selected.due
                }
            }
            selectedHomework = item
            if (item != null) {
                timetable.addHomeworkDetails(item) {
                    selectedHomework = null
                    lastHomework = null
                    render()
                    scroll.scrollTo(0, 0)
                }
            } else {
                timetable.addTabs(true, ::selectTab)
                timetable.addHeader("Homework")
                if (items.isEmpty()) timetable.addMessage("Scrape homework on your phone to see it here.")
                for (task in items) timetable.addHomework(task) { openHomework(task) }
                timetable.addView(Button(this).apply {
                    text = "Homework settings"
                    isAllCaps = false
                    setOnClickListener { chooseHomeworkDetailStyle() }
                })
            }
            return
        }
        val saved = runCatching {
            schedule?.let { it.savedDate to it.lessonsOn(now.toLocalDate()) }
        }.getOrNull()
        val rows = saved?.second.orEmpty().map { it to it.statusAt(now.toLocalTime()) }
        val message = when {
            raw.isEmpty() -> "Scrape and sync a timetable from Periodify on your phone."
            saved == null -> "Please sync a new timetable from your phone."
            rows.isEmpty() -> "No lessons saved for today."
            else -> null
        }
        val content = TimetableContent(
            now.format(DateTimeFormatter.ofPattern("EEE, d MMM")),
            rows,
            saved?.first,
            message,
            update?.let { updateMessage ?: "Update ${it.version} available" },
            installing,
        )
        if (content == lastContent) return
        val previous = lastContent
        lastContent = content
        timetable.removeAllViews()
        timetable.addTabs(false, ::selectTab)
        timetable.addHeader(content.dateLabel)
        content.message?.let(timetable::addMessage)
        val currentIndex = content.rows.indexOfFirst { it.second == LessonStatus.CURRENT }
        var currentRow: View? = null
        for ((index, pair) in content.rows.withIndex()) {
            val (lesson, status) = pair
            val active = index == currentIndex
            val row = timetable.addLesson(lesson, status, active)
            if (active) currentRow = row
        }
        if (currentIndex > 1 && (previous == null || previous.rows.isEmpty() || previous.dateLabel != content.dateLabel)) {
            currentRow?.let { row ->
                scroll.post {
                    if (row.parent == timetable) {
                        scroll.scrollTo(0, row.top - (scroll.height - row.height) / 2)
                    }
                }
            }
        }
        content.savedDate?.let { timetable.addMessage("Saved $it") }
        if (update != null && content.updateLabel != null) {
            timetable.addMessage(content.updateLabel)
            timetable.addView(Button(this).apply {
                text = "Install update"
                isEnabled = !content.installing
                setOnClickListener { install(update) }
            })
        }
        if (raw.isNotEmpty()) {
            timetable.addView(Button(this).apply {
                text = "Clear watch"
                setOnClickListener { WatchSnapshot.save(this@WatchActivity, "") }
            })
        }
    }

    private fun openHomework(item: WatchHomework) {
        if (preferences.getBoolean("homeworkDetailsAsPage", false)) {
            selectedHomework = item
            lastHomework = null
            render()
            scroll.scrollTo(0, 0)
            return
        }
        val details = WatchTimetableView(this).apply {
            val padding = (8 * resources.displayMetrics.density).toInt()
            setPadding(padding, padding, padding, padding)
            addHomeworkInfo(item)
        }
        val content = ScrollView(this).apply { addView(details) }
        homeworkDialog = AlertDialog.Builder(this)
            .setTitle(item.title)
            .setView(content)
            .setPositiveButton("Close", null)
            .show()
    }

    private fun chooseHomeworkDetailStyle() {
        val current = if (preferences.getBoolean("homeworkDetailsAsPage", false)) 1 else 0
        homeworkDialog = AlertDialog.Builder(this)
            .setTitle("Assignment details")
            .setSingleChoiceItems(arrayOf("Modal", "Full page"), current) { dialog, selected ->
                preferences.edit().putBoolean("homeworkDetailsAsPage", selected == 1).apply()
                dialog.dismiss()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun selectTab(homework: Boolean) {
        if (homeworkTab == homework && selectedHomework == null) return
        homeworkTab = homework
        selectedHomework = null
        lastHomework = null
        lastContent = null
        scroll.scrollTo(0, 0)
        render()
    }
}
