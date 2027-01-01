package com.amaia23.hydracam

import android.app.Activity
import android.view.WindowManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
class LockScreenPresenceTest {
	private val legacyFlags =
		WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
			WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON

	private fun newActivity(): Activity =
		Robolectric.buildActivity(Activity::class.java).create().get()

	@Test
	@Config(sdk = [34])
	fun enabledOnModernSdkShowsOverKeyguardAndWakesScreen() {
		val activity = newActivity()

		LockScreenPresence.apply(activity, enabled = true)

		assertTrue(shadowOf(activity).getShowWhenLocked())
		assertTrue(shadowOf(activity).getTurnScreenOn())
	}

	@Test
	@Config(sdk = [26])
	fun enabledOnOreoUsesLegacyWindowFlags() {
		val activity = newActivity()

		LockScreenPresence.apply(activity, enabled = true)

		assertEquals(legacyFlags, activity.window.attributes.flags and legacyFlags)
	}

	@Test
	@Config(sdk = [34])
	fun disabledLeavesKeyguardBehaviourUntouched() {
		val activity = newActivity()

		LockScreenPresence.apply(activity, enabled = false)

		assertFalse(shadowOf(activity).getShowWhenLocked())
		assertFalse(shadowOf(activity).getTurnScreenOn())
		assertEquals(0, activity.window.attributes.flags and legacyFlags)
	}
}
