package com.im7ames.periodify

import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.widget.FrameLayout
import android.widget.ImageView

class ComplicationPreviewActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val size = (74 * resources.displayMetrics.density).toInt()
        val artwork = ImageView(this)
        val homework = intent.getBooleanExtra("homework", false)
        artwork.setImageIcon(if (homework) stackedLessonIcon("12", "hw") else stackedLessonIcon("MAT", "ENG"))
        val frame = FrameLayout(this)
        frame.setBackgroundColor(Color.BLACK)
        frame.addView(artwork, FrameLayout.LayoutParams(size, size, Gravity.CENTER))
        setContentView(frame)
    }
}
