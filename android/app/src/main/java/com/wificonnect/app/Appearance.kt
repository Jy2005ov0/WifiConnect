package com.wificonnect.app

import android.content.Context
import androidx.annotation.StringRes
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.BrightnessMedium
import androidx.compose.material.icons.rounded.DarkMode
import androidx.compose.material.icons.rounded.LightMode
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.core.content.edit

/** The app's light/dark setting. [SYSTEM] follows the phone's own setting. */
enum class Appearance(@StringRes val title: Int, val icon: ImageVector) {
    SYSTEM(R.string.appearance_system, Icons.Rounded.BrightnessMedium),
    LIGHT(R.string.appearance_light, Icons.Rounded.LightMode),
    DARK(R.string.appearance_dark, Icons.Rounded.DarkMode);

    fun isDark(systemDark: Boolean) = when (this) {
        SYSTEM -> systemDark
        LIGHT -> false
        DARK -> true
    }

    fun save(context: Context) {
        prefs(context).edit { putString(KEY, name) }
    }

    companion object {
        private const val KEY = "appearance"

        private fun prefs(context: Context) = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

        fun load(context: Context): Appearance =
            prefs(context).getString(KEY, null)?.let { runCatching { valueOf(it) }.getOrNull() } ?: SYSTEM
    }
}

/** The app's main colour, chosen in Settings › Appearance. */
enum class Accent(val light: androidx.compose.ui.graphics.Color, val dark: androidx.compose.ui.graphics.Color, @StringRes val title: Int) {
    BLUE(androidx.compose.ui.graphics.Color(0xFF007AFF), androidx.compose.ui.graphics.Color(0xFF0A84FF), R.string.accent_blue),
    GREEN(androidx.compose.ui.graphics.Color(0xFF34C759), androidx.compose.ui.graphics.Color(0xFF30D158), R.string.accent_green),
    PURPLE(androidx.compose.ui.graphics.Color(0xFFAF52DE), androidx.compose.ui.graphics.Color(0xFFBF5AF2), R.string.accent_purple),
    ORANGE(androidx.compose.ui.graphics.Color(0xFFFF9500), androidx.compose.ui.graphics.Color(0xFFFF9F0A), R.string.accent_orange),
    PINK(androidx.compose.ui.graphics.Color(0xFFFF2D55), androidx.compose.ui.graphics.Color(0xFFFF375F), R.string.accent_pink);

    fun save(context: Context) {
        context.getSharedPreferences("settings", Context.MODE_PRIVATE).edit { putString(KEY, name) }
    }

    companion object {
        private const val KEY = "accent"

        fun load(context: Context): Accent =
            context.getSharedPreferences("settings", Context.MODE_PRIVATE).getString(KEY, null)
                ?.let { runCatching { valueOf(it) }.getOrNull() } ?: BLUE
    }
}
