package com.example.guardme

internal object WidgetRequest {
    const val ACTION = "com.example.guardme.HOME_SOS"

    fun matchesHost(widgetHost: Boolean, shortcutHost: Boolean, widget: Boolean,
                    tile: Boolean, shake: Boolean): Boolean =
        widget == widgetHost && tile == (shortcutHost && !widgetHost) && !(shortcutHost && shake)

    fun accepts(action: String?, id: Int, installed: IntArray, restored: Boolean,
                locked: Boolean, interactive: Boolean): Boolean =
        action == ACTION && id > 0 && id in installed && !restored && !locked && interactive
}
