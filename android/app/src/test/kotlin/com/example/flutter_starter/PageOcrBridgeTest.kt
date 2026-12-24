package com.example.flutter_starter

import com.google.mlkit.common.MlKitException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class PageOcrBridgeTest {
    @Test
    fun bundledModuleFailuresStopTheQueueAndInferenceCanBeProbed() {
        for (message in listOf("Failed to load text module x", "Failed to create text recognizer x",
            "Failed to init text recognizer x")) {
            assertEquals("OCR_UNAVAILABLE", ocrFailureCode(MlKitException.INTERNAL, listOf(Exception(message)), false))
        }
        val inference = Exception("Failed to run text recognizer x")
        val init = Exception("Failed to initialize detector. Model failed to load")
        assertEquals("OCR_UNAVAILABLE", ocrFailureCode(MlKitException.INTERNAL, listOf(inference, init), false))
        assertEquals("OCR_ENGINE", ocrFailureCode(MlKitException.INTERNAL, listOf(inference), false))
        assertEquals("OCR_PAGE", ocrFailureCode(MlKitException.INVALID_ARGUMENT, listOf(inference), false))
        assertEquals("OCR_UNAVAILABLE", ocrFailureCode(null, listOf(IllegalStateException()), true))
        assertEquals("OCR_UNAVAILABLE", ocrFailureCode(null, listOf(UnsatisfiedLinkError()), false))
    }

    @Test
    fun ordinaryPageUsesWholeImageAndLargeVerticalPageUsesTiles() {
        assertFalse(useOcrTiles(1920, 2560))
        assertTrue(useOcrTiles(1440, 30000))
        assertTrue(useOcrTiles(2048, 65535))
    }

    @Test
    fun imageLimitsApplyToTheUprightPageBeforeDecode() {
        assertThrows(IllegalArgumentException::class.java) { useOcrTiles(30000, 1440) }
        assertThrows(IllegalArgumentException::class.java) { useOcrTiles(4096, 40000) }
        assertThrows(IllegalArgumentException::class.java) { useOcrTiles(640, 65536) }
        assertThrows(IllegalArgumentException::class.java) { useOcrTiles(-1, -1) }
    }
}
