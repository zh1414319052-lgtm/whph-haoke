package me.ahmetcetinkaya.whph

import android.content.Context
import android.content.Intent
import android.graphics.Paint
import android.net.Uri
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONObject

class TasksRemoteViewsFactory(private val context: Context) :
  RemoteViewsService.RemoteViewsFactory {
  companion object {
    private const val TAG = "TasksRemoteViewsFactory"
  }

  private var tasks: org.json.JSONArray? = null

  override fun onCreate() {
    // Data is loaded in onDataSetChanged
  }

  override fun onDataSetChanged() {
    val widgetData = HomeWidgetPlugin.getData(context)
    val dataString = widgetData?.getString("widget_data", null)

    if (dataString != null) {
      try {
        val data = JSONObject(dataString)
        tasks = data.optJSONArray("tasks")
      } catch (e: Exception) {
        tasks = null
      }
    }
  }

  override fun onDestroy() {
    tasks = null
  }

  override fun getCount(): Int = tasks?.length() ?: 0

  override fun getViewAt(position: Int): RemoteViews {
    val views = RemoteViews(context.packageName, R.layout.widget_task_item)

    val currentTasks = tasks ?: return views
    if (position >= currentTasks.length()) return views

    try {
      val task = currentTasks.getJSONObject(position)
      val taskId = task.optString("id", "")
      val title = task.optString("title", "Unknown task")
      val isCompleted = task.optBoolean("isCompleted", false)
      val timeLabel = task.optString("timeLabel", "")
      val isOverdue = task.optBoolean("isOverdue", false)

      views.setTextViewText(R.id.task_title, title)

      if (timeLabel.isNotEmpty() && !isCompleted) {
        views.setViewVisibility(R.id.task_time_badge, View.VISIBLE)
        views.setTextViewText(R.id.task_time_badge, timeLabel)
        val badgeColor =
          if (isOverdue) {
            context.getColor(R.color.error_color)
          } else {
            context.getColor(R.color.widget_text_secondary)
          }
        views.setTextColor(R.id.task_time_badge, badgeColor)
      } else {
        views.setViewVisibility(R.id.task_time_badge, View.GONE)
      }

      // Apply strikethrough to completed tasks
      if (isCompleted) {
        views.setInt(R.id.task_title, "setPaintFlags", Paint.STRIKE_THRU_TEXT_FLAG)
        views.setImageViewResource(R.id.task_checkbox, R.drawable.ic_widget_checkbox_done)
      } else {
        views.setInt(R.id.task_title, "setPaintFlags", 0)
        views.setImageViewResource(R.id.task_checkbox, R.drawable.ic_widget_checkbox_empty)
      }

      // Fill Intent
      val fillInIntent = Intent()
      val uri = Uri.parse("whph://widget?action=toggle_task&itemId=$taskId")
      fillInIntent.data = uri
      views.setOnClickFillInIntent(R.id.task_checkbox, fillInIntent)
    } catch (e: Exception) {
      Log.e(TAG, "Error processing task at position $position", e)
    }

    return views
  }

  override fun getLoadingView(): RemoteViews? = null

  override fun getViewTypeCount(): Int = 1

  override fun getItemId(position: Int): Long =
    try {
      tasks?.getJSONObject(position)?.getString("id")?.hashCode()?.toLong() ?: position.toLong()
    } catch (e: Exception) {
      position.toLong()
    }

  override fun hasStableIds(): Boolean = true
}
