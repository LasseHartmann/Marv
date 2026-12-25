package com.marv.marv

import android.app.Activity

/** Handheld stub — Wear OS phone handoff is only compiled into the `wear` flavor. */
object WearHandoffHelper {
    fun openOnPhone(
        activity: Activity,
        url: String,
        onComplete: (Boolean) -> Unit,
    ) {
        onComplete(false)
    }
}
