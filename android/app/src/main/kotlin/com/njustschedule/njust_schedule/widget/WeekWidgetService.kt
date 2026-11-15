package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import com.njustschedule.njust_schedule.R

data class WeekWidgetItem(
    val date: String,
    val course: WidgetCourse,
)

fun weekWidgetItems(data: WidgetData?, today: String): List<WeekWidgetItem> {
    if (data == null || !data.hasStartDate) return emptyList()
    val monday = WidgetDates.mondayOf(today)
    return (0..6)
        .flatMap { dayOffset ->
            val date = WidgetDates.addDays(monday, dayOffset)
            data.coursesOn(date)
                .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
                .map { WeekWidgetItem(date = date, course = it) }
        }
}

class WeekWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        WeekWidgetFactory(applicationContext)
}

private class WeekWidgetFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {
    private var items: List<WeekWidgetItem> = emptyList()

    override fun onCreate() = Unit

    override fun onDataSetChanged() {
        items = weekWidgetItems(
            data = WidgetStore.load(context),
            today = WidgetDates.dateOf(System.currentTimeMillis()),
        )
    }

    override fun onDestroy() {
        items = emptyList()
    }

    override fun getCount(): Int = items.size

    override fun getViewAt(position: Int): RemoteViews? {
        val item = items.getOrNull(position) ?: return null
        val course = item.course
        val views = RemoteViews(context.packageName, R.layout.widget_week_item)
        views.setTextViewText(R.id.week_item_day, WidgetDates.weekdayOf(item.date))
        views.setTextViewText(
            R.id.week_item_date,
            item.date.takeLast(5).replace('-', '/'),
        )
        views.setTextViewText(R.id.week_item_title, course.title)
        views.setTextViewText(
            R.id.week_item_detail,
            listOf(
                course.timeRangeText.ifBlank {
                    if (course.online) "线上" else ""
                },
                course.sectionRangeText,
                course.location,
            ).filter { it.isNotBlank() }.joinToString("  "),
        )
        views.setInt(
            R.id.week_item_accent,
            "setBackgroundColor",
            course.color or 0xFF000000.toInt(),
        )
        views.setOnClickFillInIntent(R.id.week_item_root, Intent())
        return views
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long =
        items.getOrNull(position)?.course?.stableId?.hashCode()?.toLong() ?: position.toLong()

    override fun hasStableIds(): Boolean = true
}

fun weekWidgetAdapterIntent(context: Context, appWidgetId: Int): Intent =
    Intent(context, WeekWidgetService::class.java).apply {
        putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
    }
