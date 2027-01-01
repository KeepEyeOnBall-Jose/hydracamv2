package com.amaia23.hydracam.court

import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.view.Surface
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers

/** Android lifecycle only: frame contents and EGL rendering are verified on the actual camera. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28], manifest = Config.NONE)
class CourtPreviewFanoutTest {
    @Test
    fun aRejectedThirdCameraOutputSharesTheProxyBeforeDroppingLivePreview() {
        val start = PreviewRoute.initial(rotated = false, hasPreview = true, uhd = false)
        val attempts = generateSequence(start) { it.afterRejection() }.take(4).toList()
        assertEquals(listOf(PreviewRoute.DIRECT, PreviewRoute.SHARED, PreviewRoute.OFF), attempts)
    }

    @Test
    fun ultraHdAlreadySharesAndNoPreviewStaysDirectToTheRecordingEncoders() {
        assertEquals(PreviewRoute.SHARED, PreviewRoute.initial(rotated = false, hasPreview = true, uhd = true))
        assertEquals(PreviewRoute.OFF, PreviewRoute.initial(rotated = false, hasPreview = false, uhd = false))
        assertEquals(null, PreviewRoute.OFF.afterRejection())
    }

    @Test
    fun aRequiredRotationCannotFallBackToUnrotatedRecording() {
        assertEquals(PreviewRoute.ROTATED, PreviewRoute.initial(rotated = true, hasPreview = false, uhd = false))
        assertEquals(null, PreviewRoute.ROTATED.afterRejection())
    }

    @Test
    fun livePreviewKeepsRawOrientationWhileRecordingOutputsTurn() {
        val raw = floatArrayOf(
            0.8f, 0f, 0f, 0f,
            0f, -0.6f, 0f, 0f,
            0f, 0f, 1f, 0f,
            0.1f, 0.8f, 0f, 1f,
        )
        val turned = floatArrayOf(
            -0.8f, 0f, 0f, 0f,
            0f, 0.6f, 0f, 0f,
            0f, 0f, 1f, 0f,
            0.9f, 0.2f, 0f, 1f,
        )
        val output = FloatArray(16)
        // Reuse the same matrix, as the GL loop does, across idle and retained recording pipelines.
        listOf(0, 180, 180, 0).forEach { rotation ->
            listOf("master", "preview", "proxy", "preview").forEach { name ->
                CourtPreviewFanout.outputTextureMatrix(raw, output, name, rotation)
                val expected = if (name == "preview" || rotation == 0) raw else turned
                assertArrayEquals("$name at $rotation", expected, output, 0.000001f)
            }
        }
    }

    @Test
    fun cameraSensorQuarterTurnsAreRemovedWithoutLosingCropOrGlFlip() {
        val nativeCrop = floatArrayOf(
            0.8f, 0f, 0f, 0f,
            0f, -0.6f, 0f, 0f,
            0f, 0f, 1f, 0f,
            0.1f, 0.8f, 0f, 1f,
        )
        val cameraTransforms = mapOf(
            90 to floatArrayOf(
                0f, -0.6f, 0f, 0f,
                -0.8f, 0f, 0f, 0f,
                0f, 0f, 1f, 0f,
                0.9f, 0.8f, 0f, 1f,
            ),
            270 to floatArrayOf(
                0f, 0.6f, 0f, 0f,
                0.8f, 0f, 0f, 0f,
                0f, 0f, 1f, 0f,
                0.1f, 0.2f, 0f, 1f,
            ),
        )
        cameraTransforms.forEach { (sensorOrientation, matrix) ->
            CourtPreviewFanout.removeCameraRotation(matrix, sensorOrientation)
            assertArrayEquals("sensor $sensorOrientation", nativeCrop, matrix, 0.000001f)
            CourtPreviewFanout.rotateHalfTurn(matrix)
            assertArrayEquals(
                floatArrayOf(-0.8f, 0f, 0f, 0f, 0f, 0.6f, 0f, 0f, 0f, 0f, 1f, 0f, 0.9f, 0.2f, 0f, 1f),
                matrix,
                0.000001f,
            )
        }
    }

    @Test
    fun aHalfTurnMapsOppositeCornersInsideTheCameraTextureCrop() {
        // SurfaceTexture's vertical flip and crop must remain outside the image rotation.
        val cameraTransform = floatArrayOf(
            0.8f, 0f, 0f, 0f,
            0f, -0.6f, 0f, 0f,
            0f, 0f, 1f, 0f,
            0.1f, 0.8f, 0f, 1f,
        )
        CourtPreviewFanout.rotateHalfTurn(cameraTransform)
        assertArrayEquals(floatArrayOf(-0.8f, 0f, 0f, 0f), cameraTransform.copyOfRange(0, 4), 0.000001f)
        assertArrayEquals(floatArrayOf(0f, 0.6f, 0f, 0f), cameraTransform.copyOfRange(4, 8), 0.000001f)
        assertArrayEquals(floatArrayOf(0.9f, 0.2f, 0f, 1f), cameraTransform.copyOfRange(12, 16), 0.000001f)
    }

    @Before
    fun androidSentinelsWithoutANativeGlDriver() {
        // Robolectric does not initialize EGL's native sentinel handles. No rendering is mocked:
        // this test deliberately never starts GL and only exercises queued-callback shutdown.
        ReflectionHelpers.setStaticField(EGL14::class.java, "EGL_NO_DISPLAY", mock(EGLDisplay::class.java))
        ReflectionHelpers.setStaticField(EGL14::class.java, "EGL_NO_CONTEXT", mock(EGLContext::class.java))
        ReflectionHelpers.setStaticField(EGL14::class.java, "EGL_NO_SURFACE", mock(EGLSurface::class.java))
    }

    private fun output(name: String) = CourtPreviewFanout.Output(name, mock(Surface::class.java), 640, 360) { 30 }

    @Test
    fun aLostPreviewWindowIsDroppedWhileRecordingTiersKeepDrawing() {
        // 2026-11-29 and 12-01: the preview encoder's EGL window failed eglSwapBuffers at match start,
        // the throw escaped the frame callback and killed the app mid-recording.
        val master = output("master")
        val proxy = output("proxy")
        val preview = output(CourtPreviewFanout.PREVIEW)
        val drawn = mutableListOf<String>()
        val lost = mutableListOf<String>()
        repeat(2) {
            CourtPreviewFanout.drawDue(
                listOf(master, proxy, preview),
                draw = {
                    drawn += it.name
                    if (it === preview) "eglSwapBuffers failed: 0x300d" else null
                },
                onLost = { output, error -> lost += "${output.name}: $error" },
            )
        }
        assertEquals(listOf("preview: eglSwapBuffers failed: 0x300d"), lost)
        assertEquals(listOf("master", "proxy", "preview", "master", "proxy"), drawn)
        assertEquals("eglSwapBuffers failed: 0x300d", preview.lost)
        assertEquals(listOf(2L, 2L, 0L), listOf(master, proxy, preview).map { it.framesDrawn.get() })
    }

    @Test
    fun aRecordingTierEglFailureStillFailsLoudWithItsName() {
        // A lost proxy or master means a lost recording: keep failing the recorder, now with the output and error.
        val error = assertThrows(IllegalStateException::class.java) {
            CourtPreviewFanout.drawDue(
                listOf(output("proxy"), output(CourtPreviewFanout.PREVIEW)),
                draw = { if (it.name == "proxy") "eglSwapBuffers failed: 0x300b" else null },
                onLost = { _, _ -> error("a recording tier is never dropped") },
            )
        }
        assertTrue(error.message, error.message!!.contains("proxy: eglSwapBuffers failed: 0x300b"))
    }

    @Test
    fun aLateCameraFrameAfterReleaseCannotTouchDestroyedGlResources() {
        val fanout = CourtPreviewFanout(emptyList(), 1280, 720, 30)
        val texture = mock(SurfaceTexture::class.java)
        val surface = mock(Surface::class.java)
        ReflectionHelpers.setField(fanout, "texture", texture)
        ReflectionHelpers.setField(fanout, "inputSurface", surface)

        fanout.release()
        // A frame callback already queued on the GL looper can still arrive during quitSafely.
        fanout.onFrameAvailable(texture)

        verify(texture).setOnFrameAvailableListener(null)
        verify(texture).release()
        verify(surface).release()
        assertEquals(0L, fanout.framesDrawn.get())
    }

    @Test
    fun releaseAlsoHandlesASetupThatFailedBeforeCreatingSurfaces() {
        val fanout = CourtPreviewFanout(emptyList(), 1280, 720, 30)
        fanout.release()
        fanout.onFrameAvailable(mock(SurfaceTexture::class.java))
        assertEquals(0L, fanout.framesDrawn.get())
    }
}
