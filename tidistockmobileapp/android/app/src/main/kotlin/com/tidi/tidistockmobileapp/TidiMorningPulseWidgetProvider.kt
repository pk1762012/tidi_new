package com.tidi.tidistockmobileapp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.widget.RemoteViews

/**
 * Android Home-Screen Morning Pulse Widget displaying Manoj's 8:30 AM Market
 * Briefing summary (English / Kannada), Nifty mood badge, and 1-tap Play deep link.
 */
class TidiMorningPulseWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        const val PREFS_NAME = "TidiMorningPulseWidgetPrefs"
        const val DEFAULT_DEEP_LINK = "tidiwealth://morning-pulse/play"

        fun refreshAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, TidiMorningPulseWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isNotEmpty()) {
                for (id in ids) {
                    updateAppWidget(context, manager, id)
                }
            }
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val title = prefs.getString("title", "TIDI Morning Pulse") ?: "TIDI Morning Pulse"
            val subtitle = prefs.getString(
                "subtitle",
                "Tap to listen to Manoj's 8:30 AM Market Briefing"
            ) ?: "Tap to listen to Manoj's 8:30 AM Market Briefing"
            val mood = (prefs.getString("niftyMood", "neutral") ?: "neutral").lowercase()
            val moodLabel = prefs.getString("moodLabel", "NEUTRAL") ?: "NEUTRAL"
            val niftyLevel = prefs.getString("niftyLevel", "") ?: ""
            val niftyChangePct = prefs.getString("niftyChangePct", "") ?: ""
            val deepLink = prefs.getString("playDeepLink", DEFAULT_DEEP_LINK) ?: DEFAULT_DEEP_LINK
            val language = prefs.getString("language", "en") ?: "en"

            val views = RemoteViews(context.packageName, R.layout.widget_tidi_morning_pulse)
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_subtitle, subtitle)

            val moodBadgeText = buildString {
                append(moodLabel)
                if (niftyLevel.isNotBlank()) {
                    append(" • ")
                    append(niftyLevel)
                }
                if (niftyChangePct.isNotBlank()) {
                    append(" (")
                    append(niftyChangePct)
                    append(")")
                }
            }
            views.setTextViewText(R.id.widget_mood_badge, moodBadgeText)

            val moodColor = when (mood) {
                "bullish" -> Color.parseColor("#34D399")
                "bearish" -> Color.parseColor("#F87171")
                else -> Color.parseColor("#FBBF24")
            }
            views.setTextColor(R.id.widget_mood_badge, moodColor)

            val playLabel = if (language == "kn") "▶ ಕೇಳಿ" else "▶ Play 8:30 AM"
            views.setTextViewText(R.id.widget_play_button, playLabel)

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse(deepLink)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                appWidgetId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            views.setOnClickPendingIntent(R.id.widget_play_button, pendingIntent)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
