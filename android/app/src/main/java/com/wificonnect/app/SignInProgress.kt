package com.wificonnect.app

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * Where a sign-in has got to, for TapIn's step-by-step feedback ("Found the login page",
 * "Signing in", "Checking the internet").
 */
object SignInProgress {
    enum class Step { FINDING, SIGNING_IN, CHECKING }

    /** The step in progress; null when not signing in. */
    var step by mutableStateOf<Step?>(null)
        private set
    /** The login page's address, once found (e.g. 203.0.144.1). */
    var portal by mutableStateOf<String?>(null)
        private set

    fun report(step: Step, portal: String? = null) {
        this.step = step
        if (portal != null) this.portal = portal
    }

    fun reset() {
        step = null
        portal = null
    }

    /** For the README screenshots. */
    fun showDemo() {
        step = Step.SIGNING_IN
        portal = "203.0.144.1"
    }
}
