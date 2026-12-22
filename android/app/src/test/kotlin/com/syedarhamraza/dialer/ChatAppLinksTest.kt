package com.syedarhamraza.dialer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ChatAppLinksTest {
    private fun app(pkg: String) = ContactExtras.APPS.single { it.pkg == pkg }

    @Test
    fun eachAppOpensAChatByItsOwnLink() {
        assertEquals("https://wa.me/923001234567", app("com.whatsapp").linkFor("923001234567"))
        assertEquals("https://wa.me/923001234567", app("com.whatsapp.w4b").linkFor("923001234567"))
        assertEquals(2, ContactExtras.APPS.size)
    }

    @Test
    fun onlyWhatsAppRowsHoldTheNumber() {
        assertTrue(app("com.whatsapp").rowHasNumber)
        assertTrue(app("com.whatsapp.w4b").rowHasNumber)
    }
}
