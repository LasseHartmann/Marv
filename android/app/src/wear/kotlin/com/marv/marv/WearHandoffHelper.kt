package com.marv.marv

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.wear.remote.interactions.RemoteActivityHelper
import java.util.concurrent.Executors

/**
 * Wear OS native handoff to the paired Android phone using Jetpack Wear
 * RemoteActivityHelper (works over Bluetooth or Wi-Fi without extra pairing).
 */
object WearHandoffHelper {
    private val executor = Executors.newSingleThreadExecutor()

    fun openOnPhone(
        activity: Activity,
        url: String,
        onComplete: (Boolean) -> Unit,
    ) {
        try {
            val helper = RemoteActivityHelper(activity, executor)
            val remoteIntent = Intent(Intent.ACTION_VIEW)
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .setData(Uri.parse(url))
            val future = helper.startRemoteActivity(remoteIntent)
            future.addListener(
                {
                    val ok = try {
                        future.get()
                        true
                    } catch (_: Exception) {
                        false
                    }
                    activity.runOnUiThread { onComplete(ok) }
                },
                executor,
            )
        } catch (_: Exception) {
            activity.runOnUiThread { onComplete(false) }
        }
    }
}
