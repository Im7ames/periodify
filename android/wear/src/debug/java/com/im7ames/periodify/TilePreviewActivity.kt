package com.im7ames.periodify

import android.app.Activity
import android.content.ComponentName
import android.graphics.Color
import android.os.Bundle
import android.widget.FrameLayout
import androidx.wear.protolayout.DeviceParametersBuilders
import androidx.wear.protolayout.StateBuilders.State
import androidx.wear.protolayout.expression.VersionBuilders.VersionInfo
import androidx.wear.tiles.RequestBuilders.ResourcesRequest
import androidx.wear.tiles.RequestBuilders.TileRequest
import androidx.wear.tiles.connection.DefaultTileClient
import androidx.wear.tiles.renderer.TileRenderer

class TilePreviewActivity : Activity() {
    private lateinit var frame: FrameLayout
    private lateinit var renderer: TileRenderer
    private lateinit var client: DefaultTileClient
    private val device by lazy {
        val config = resources.configuration
        DeviceParametersBuilders.DeviceParameters.Builder()
            .setScreenWidthDp(config.screenWidthDp)
            .setScreenHeightDp(config.screenHeightDp)
            .setScreenDensity(resources.displayMetrics.density)
            .setFontScale(config.fontScale)
            .setScreenShape(DeviceParametersBuilders.SCREEN_SHAPE_ROUND)
            .setRendererSchemaVersion(VersionInfo.Builder().setMajor(1).setMinor(400).build())
            .build()
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        frame = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        setContentView(frame)
        client = DefaultTileClient(applicationContext, ComponentName(this, TimetableTileService::class.java), mainExecutor)
        renderer = TileRenderer.Builder(this, mainExecutor, ::request).build()
        request(State.Builder().build())
    }

    private fun request(state: State) {
        val pending = client.requestTile(
            TileRequest.Builder().setDeviceConfiguration(device).setCurrentState(state).build(),
        )
        pending.addListener({
            val tile = pending.get()
            val layout = checkNotNull(tile.tileTimeline?.timelineEntries?.firstOrNull()?.layout)
            val pendingResources = client.requestTileResourcesAsync(
                ResourcesRequest.Builder().setVersion(tile.resourcesVersion)
                    .setDeviceConfiguration(device).build(),
            )
            pendingResources.addListener({
                frame.removeAllViews()
                val inflation = renderer.inflateAsync(layout, pendingResources.get(), frame)
                inflation.addListener({ inflation.get() }, mainExecutor)
            }, mainExecutor)
        }, mainExecutor)
    }
}
