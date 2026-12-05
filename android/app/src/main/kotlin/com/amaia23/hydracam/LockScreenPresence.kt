package com.amaia23.hydracam

import android.app.Activity
import android.os.Build
import android.view.WindowManager

/**
 * Lets a remotely operated fleet phone run HydraCam over its PIN keyguard.
 *
 * The hand-held app drives camera, discovery and the master/slave socket from
 * the Flutter UI, which only advances while the activity is visible. On a
 * locked phone the keyguard covers it, so a remote `am start` never gets past
 * the first route. Fleet builds opt in with `-PhydracamShowWhenLocked=true`;
 * store builds leave the keyguard in charge.
 */
object LockScreenPresence {
	fun apply(activity: Activity, enabled: Boolean) {
		if (!enabled) {
			return
		}
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
			activity.setShowWhenLocked(true)
			activity.setTurnScreenOn(true)
		} else {
			@Suppress("DEPRECATION")
			activity.window.addFlags(
				WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
					WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
			)
		}
	}
}
