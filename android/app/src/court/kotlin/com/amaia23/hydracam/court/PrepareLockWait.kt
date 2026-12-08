package com.amaia23.hydracam.court

/**
 * How long a `record.prepare` holds its ack for the session's 3A lock. K2 waits up to 5 s for every
 * camera's ack, then starts them all 1.5 s after the last one. A camera the prepare opens (a cold
 * S10e) locks about 1.5 s after opening, which is after that start: its first second recorded on
 * auto exposure, and `recording.started.applied` reported the unlocked values, so K2 flagged the
 * camera as a capture mismatch (Court 2, 2026-12-04 and 2026-12-08).
 */
internal const val PREPARE_LOCK_WAIT_MS = 3_500L

internal const val PREPARE_LOCK_POLL_MS = 50L

/** Polls [locked] until it holds or [timeoutMs] have passed since [startMs]; true when it locked. */
internal fun awaitLocked(
    startMs: Long,
    timeoutMs: Long,
    now: () -> Long,
    sleep: (Long) -> Unit,
    locked: () -> Boolean,
): Boolean {
    while (!locked()) {
        if (now() - startMs >= timeoutMs) {
            return false
        }
        sleep(PREPARE_LOCK_POLL_MS)
    }
    return true
}
