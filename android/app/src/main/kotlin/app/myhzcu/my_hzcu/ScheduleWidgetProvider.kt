package app.myhzcu.my_hzcu

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

class ScheduleWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (widgetId in appWidgetIds) {
            updateSingleWidget(context, appWidgetManager, widgetId)
        }
    }

    companion object {
        const val PREFS_NAME = "myhzcu_schedule_widget"
        const val KEY_ITEMS_JSON = "items_json"

        fun saveAndRefresh(context: Context, itemsJson: String) {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_ITEMS_JSON, itemsJson)
                .apply()
            updateAllWidgets(context)
        }

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, ScheduleWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            for (id in ids) {
                updateSingleWidget(context, manager, id)
            }
        }

        private fun updateSingleWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val views = RemoteViews(context.packageName, R.layout.schedule_widget)

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)

            val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getString(KEY_ITEMS_JSON, "[]") ?: "[]"

            val (headline, items) = computeDisplaySummary(raw)
            views.setTextViewText(R.id.widget_headline, headline)

            val cardIds = intArrayOf(
                R.id.widget_card_0,
                R.id.widget_card_1,
                R.id.widget_card_2,
            )
            val titleIds = intArrayOf(
                R.id.widget_card_0_title,
                R.id.widget_card_1_title,
                R.id.widget_card_2_title,
            )
            val timeIds = intArrayOf(
                R.id.widget_card_0_time,
                R.id.widget_card_1_time,
                R.id.widget_card_2_time,
            )
            val locationIds = intArrayOf(
                R.id.widget_card_0_location,
                R.id.widget_card_1_location,
                R.id.widget_card_2_location,
            )
            val watermarkIds = intArrayOf(
                R.id.widget_card_0_watermark,
                R.id.widget_card_1_watermark,
                R.id.widget_card_2_watermark,
            )

            if (items.isEmpty()) {
                views.setViewVisibility(R.id.widget_cards_row, View.GONE)
            } else {
                views.setViewVisibility(R.id.widget_cards_row, View.VISIBLE)
                for (i in cardIds.indices) {
                    if (i < items.size) {
                        val item = items[i]
                        views.setViewVisibility(cardIds[i], View.VISIBLE)
                        views.setTextViewText(titleIds[i], item.optString("title"))
                        views.setTextViewText(timeIds[i], item.optString("time"))
                        views.setTextViewText(locationIds[i], item.optString("location"))
                        views.setTextViewText(watermarkIds[i], item.optString("watermark", "课"))
                    } else {
                        views.setViewVisibility(cardIds[i], View.GONE)
                    }
                }
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun computeDisplaySummary(rawJson: String): Pair<String, List<JSONObject>> {
            val all = mutableListOf<JSONObject>()
            try {
                val array = JSONArray(rawJson)
                for (i in 0 until array.length()) {
                    val obj = array.optJSONObject(i)
                    if (obj != null) {
                        all.add(obj)
                    }
                }
            } catch (_: Exception) {
                return Pair("今明两天都没有安排", emptyList())
            }

            val cal = Calendar.getInstance()
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val todayStr = fmt.format(cal.time)
            val nowMinutes = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)

            cal.add(Calendar.DAY_OF_YEAR, 1)
            val tomorrowStr = fmt.format(cal.time)

            val todayRemaining = all.filter { obj ->
                obj.optString("date") == todayStr &&
                    obj.optInt("effectiveEndMinute", 0) > nowMinutes
            }.sortedBy { it.optInt("startMinute", 0) }

            if (todayRemaining.isNotEmpty()) {
                return Pair("今日有 ${todayRemaining.size} 个日程安排", todayRemaining)
            }

            val tomorrowItems = all.filter { obj ->
                obj.optString("date") == tomorrowStr
            }.sortedBy { it.optInt("startMinute", 0) }

            if (tomorrowItems.isNotEmpty()) {
                return Pair("明日有 ${tomorrowItems.size} 个日程安排", tomorrowItems)
            }

            return Pair("今明两天都没有安排", emptyList())
        }
    }
}
