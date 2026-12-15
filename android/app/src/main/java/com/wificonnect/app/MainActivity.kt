package com.wificonnect.app

import androidx.compose.foundation.background
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.material3.MaterialTheme
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.ui.res.stringResource
import androidx.activity.ComponentActivity
import androidx.fragment.app.FragmentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.ui.unit.dp
import androidx.compose.ui.draw.blur
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.ui.Alignment
import android.content.pm.ActivityInfo
import androidx.compose.ui.Modifier
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.viewmodel.compose.viewModel

/** Lives as long as the app's process. */
private object AppSession {
    var started = false
}

class MainActivity : FragmentActivity() {
    companion object {
        private const val PENDING_SETUP = "pendingSetup"
        /** From the "Logged out" notification: open and sign in. */
        const val CONNECT_NOW = "connectNow"
    }

    private val connectNow = mutableStateOf(false)

    /** A classmate's setup from a wificonnect://setup link, waiting for confirmation. */
    private val incomingSetup = mutableStateOf<SharedSetup?>(null)

    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(AppLanguage.wrap(newBase))
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        incomingSetup.value?.let { outState.putString(PENDING_SETUP, it.toUrl()) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getBooleanExtra(CONNECT_NOW, false)) connectNow.value = true
        SharedSetup.fromUrl(intent.dataString)?.let { incomingSetup.value = it }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Phones stay upright; tablets turn with the screen.
        if (resources.configuration.smallestScreenWidthDp < 600) {
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        incomingSetup.value = SharedSetup.fromUrl(
            // Keep a classmate's setup waiting for confirmation when the screen is recreated (e.g. dark mode).
            if (savedInstanceState == null) intent?.dataString else savedInstanceState.getString(PENDING_SETUP)
        )
        enableEdgeToEdge()
        AutoLogin.sync(this)
        if (savedInstanceState == null && intent.getBooleanExtra(CONNECT_NOW, false)) connectNow.value = true

        val demo = if (BuildConfig.DEBUG) Demo.from(intent, this) else null
        val testAction = if (BuildConfig.DEBUG) intent.getStringExtra("testAction") else null
        val isTest = BuildConfig.DEBUG && intent.hasExtra("testStudentId")
        if (BuildConfig.DEBUG) applyTestExtras()

        setContent {
            val context = LocalContext.current
            var appearance by remember { mutableStateOf(Appearance.load(context)) }
            var accent by remember { mutableStateOf(Accent.load(context)) }
            val dark = appearance.isDark(isSystemInDarkTheme())

            // Match the status and navigation bar icons to the chosen appearance.
            DisposableEffect(dark) {
                val style = SystemBarStyle.auto(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT) { dark }
                enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
                onDispose { }
            }

            val changeAppearance: (Appearance) -> Unit = {
                appearance = it
                it.save(context)
            }

            WifiConnectTheme(dark = dark, accent = accent) {
                val model: ConnectionViewModel = viewModel()
                val speedTest: SpeedTestViewModel = viewModel()
                if (BuildConfig.TAPIN) {
                    // TapIn: the Lecture 3 layout (see TapIn.kt). WiFi Connect's layout is below.
                    LaunchedEffect(Unit) {
                        demo?.state?.let { model.state = it }
                        if (demo != null) speedTest.showDemoResult()
                        if (demo?.state == ConnectionState.Working) SignInProgress.showDemo()
                    }
                    LaunchedEffect(connectNow.value) {
                        if (connectNow.value) {
                            connectNow.value = false
                            if (Credentials.isConfigured(context)) model.connect()
                        }
                    }
                    TapInApp(
                        model = model,
                        speedTest = speedTest,
                        appearance = appearance,
                        onAppearanceChange = changeAppearance,
                        accent = accent,
                        onAccentChange = {
                            accent = it
                            it.save(context)
                        },
                        onLanguageChange = { AppLanguage.set(this@MainActivity, it) },
                        onImport = { incomingSetup.value = it },
                        demoScreen = demo?.screen,
                        isDemo = demo != null,
                    )
                } else {
                var hasCredentials by remember { mutableStateOf(Credentials.isConfigured(context)) }
                var showSettings by rememberSaveable { mutableStateOf(demo?.showSettings ?: !hasCredentials) }
                var showHistory by rememberSaveable { mutableStateOf(demo?.showHistory ?: false) }
                var showShare by rememberSaveable { mutableStateOf(demo?.showShare ?: false) }
                var showSpeed by rememberSaveable { mutableStateOf(demo?.showSpeed ?: false) }
                var showHelp by rememberSaveable { mutableStateOf(demo?.showHelp ?: false) }
                var showServices by rememberSaveable { mutableStateOf(demo?.screen == "services") }
                var showStats by rememberSaveable { mutableStateOf(demo?.screen == "stats") }
                var showSpeedHistory by rememberSaveable { mutableStateOf(demo?.screen == "speedHistory") }
                // Bumped when settings change outside the main screen, so it shows the new Wi-Fi name.
                var settingsVersion by remember { mutableStateOf(0) }
                // The welcome page shows each time the app opens, unless turned off in Settings (and not in
                // screenshots or tests unless asked for).
                var showWelcome by rememberSaveable {
                    mutableStateOf(
                        demo?.showWelcome
                            ?: (!(BuildConfig.DEBUG && intent.hasExtra("testStudentId")) && PortalSettings.load(context).showWelcome)
                    )
                }
                LaunchedEffect(Unit) { if (demo?.speedResult == true) speedTest.showDemoResult() }
                // With the app lock on, never reopen Settings (and the password) without unlocking,
                // e.g. when Android restores the app after closing it in the background.
                LaunchedEffect(Unit) {
                    // Only when the app process starts (e.g. Android restoring it), not when the
                    // screen is redrawn for a language or dark-mode change after you unlocked.
                    if (!AppSession.started && demo == null && hasCredentials &&
                        PortalSettings.load(context).requireUnlock
                    ) {
                        showSettings = false
                        showHistory = false
                        showShare = false
                    }
                    AppSession.started = true
                }

                // Lets automatic sign-in tell you when it has signed you in.
                val notificationPermission = rememberLauncherForActivityResult(RequestPermission()) { }
                fun askForNotifications() {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
                    }
                }

                LaunchedEffect(Unit) { demo?.state?.let { model.state = it } }
                // Tapped "Logged out of utarwifi": sign in again.
                LaunchedEffect(connectNow.value) {
                    if (connectNow.value) {
                        connectNow.value = false
                        showWelcome = false
                        if (hasCredentials) model.connect()
                    }
                }

                // Opening the app on campus signs you in straight away.
                LifecycleResumeEffect(Unit) {
                    if (testAction == "signOut") {
                        model.signOut()
                    } else if (isTest) {
                        // The end-to-end test stands in for tapping the circle.
                        model.connect()
                    } else if (demo == null) {
                        // Opening the app doesn't sign in by itself, but it does show Connected when
                        // automatic sign-in already did, and Tap to Connect once you've left the Wi-Fi.
                        model.catchUp()
                    }
                    onPauseOrDispose { }
                }

                incomingSetup.value?.let { setup ->
                    AlertDialog(
                        onDismissRequest = { incomingSetup.value = null },
                        title = { Text(stringResource(R.string.import_title)) },
                        text = {
                            Text(
                                stringResource(
                                    R.string.import_message,
                                    setup.wifiName,
                                    stringResource(if (setup.useCustomPortal) R.string.login_mode_manual else R.string.login_mode_auto),
                                )
                            )
                        },
                        confirmButton = {
                            TextButton(onClick = {
                                setup.apply(context)
                                settingsVersion++
                                incomingSetup.value = null
                            }) { Text(stringResource(R.string.import_use)) }
                        },
                        dismissButton = {
                            TextButton(onClick = { incomingSetup.value = null }) { Text(stringResource(R.string.cancel)) }
                        },
                    )
                }

                val reduceMotion = rememberReduceMotion()
                // Behind the welcome page the app is blurred, so the page reads as frosted glass.
                val blur by animateDpAsState(if (showWelcome) 28.dp else 0.dp, label = "blur")
                // The app's own background, so the phone's light/dark window doesn't flash through
                // while screens cross-fade when the app's appearance differs from the phone's.
                Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
                AnimatedContent(
                    // Out of TalkBack's reach while the welcome page covers it.
                    modifier = Modifier
                        .blur(blur)
                        .then(if (showWelcome) Modifier.clearAndSetSemantics {} else Modifier),
                    targetState = when {
                        showSpeedHistory -> 8
                        showStats -> 7
                        showServices -> 6
                        showHelp -> 5
                        showSpeed -> 4
                        // From Settings or straight from the main page's tiles.
                        showShare -> 3
                        showHistory -> 2
                        showSettings -> 1
                        else -> 0
                    },
                    // Pages come in from the right and go back out to the right, like iOS. With
                    // animations off they just fade.
                    transitionSpec = {
                        if (reduceMotion) {
                            fadeIn() togetherWith fadeOut()
                        } else if (depth(targetState) > depth(initialState)) {
                            (slideInHorizontally { it } + fadeIn()) togetherWith (slideOutHorizontally { -it / 4 } + fadeOut())
                        } else {
                            (slideInHorizontally { -it / 4 } + fadeIn()) togetherWith (slideOutHorizontally { it } + fadeOut())
                        }
                    },
                    label = "screen",
                ) { screen ->
                    // On a tablet, pages other than the main one keep a readable width, centred.
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                    Box(if (screen == 0) Modifier.fillMaxSize() else Modifier.fillMaxHeight().widthIn(max = 720.dp).fillMaxWidth()) {
                    // Ask for a fingerprint first when the app lock is on. `then` runs only once
                    // Settings really opens, so cancelling the prompt leaves you where you were.
                    val openSettings: (then: () -> Unit) -> Unit = { then ->
                        if (hasCredentials && PortalSettings.load(context).requireUnlock) {
                            AppLock.authenticate(this@MainActivity, getString(R.string.lock_open_settings)) { ok ->
                                if (ok) {
                                    then()
                                    showSettings = true
                                }
                            }
                        } else {
                            then()
                            showSettings = true
                        }
                    }
                    if (screen == 8) {
                        SpeedHistoryScreen(onBack = { showSpeedHistory = false })
                    } else if (screen == 7) {
                        StatsScreen(onBack = { showStats = false })
                    } else if (screen == 6) {
                        ServiceCheckScreen(onBack = { showServices = false }, demo = demo != null)
                    } else if (screen == 5) {
                        HowToScreen(
                            hasCredentials = hasCredentials,
                            onBack = { showHelp = false },
                            onOpenSettings = { openSettings { showHelp = false } },
                        )
                    } else if (screen == 4) {
                        SpeedTestScreen(speedTest, onBack = { showSpeed = false }, onOpenHistory = { showSpeedHistory = true })
                    } else if (screen == 3) {
                        ShareSetupScreen(
                            onBack = { showShare = false },
                            onImport = { incomingSetup.value = it },
                        )
                    } else if (screen == 2) {
                        HistoryScreen(onBack = { showHistory = false })
                    } else if (screen == 1) {
                        SettingsScreen(
                            appearance = appearance,
                            onAppearanceChange = changeAppearance,
                            accent = accent,
                            onAccentChange = {
                                accent = it
                                it.save(context)
                            },
                            onLanguageChange = { AppLanguage.set(this@MainActivity, it) },
                            onOpenHistory = { showHistory = true },
                            onOpenShare = { showShare = true },
                            onDone = {
                                hasCredentials = Credentials.isConfigured(context)
                                showSettings = false
                                settingsVersion++
                                if (PortalSettings.load(context).autoLogin) askForNotifications()
                            },
                        )
                    } else {
                        key(settingsVersion) {
                        MainScreen(
                            state = model.state,
                            hasCredentials = hasCredentials,
                            onConnect = { if (hasCredentials) model.connect() else showSettings = true },
                            onOpenSettings = { openSettings {} },
                            appearance = appearance,
                            onAppearanceChange = changeAppearance,
                            onSignOut = { model.signOut() },
                            speedSummary = speedTest.summary,
                            onOpenSpeedTest = { showSpeed = true },
                            onOpenHelp = { showHelp = true },
                            onOpenHistory = { showHistory = true },
                            onOpenShare = { showShare = true },
                            onOpenServices = { showServices = true },
                            onOpenStats = { showStats = true },
                            onSwitchAccount = { account ->
                                Accounts.switchTo(context, account)
                                hasCredentials = Credentials.isConfigured(context)
                                settingsVersion++
                            },
                        )
                        }
                    }
                    }
                    }
                }
                if (showWelcome) WelcomeScreen(onFinish = { showWelcome = false })
                }
                }
            }
        }
    }
}

/** Debug-only launch extras used by the end-to-end test: a mock login page and a test account. */
private fun ComponentActivity.applyTestExtras() {
    intent.getStringExtra("testProbeUrl")?.let { PortalLogin.probeUrl = java.net.URL(it) }
    intent.getStringExtra("testStudentId")?.let { Credentials.setStudentId(this, it) }
    intent.getStringExtra("testPassword")?.let { Credentials.setPassword(this, it) }
}

/** Debug-only launch extras used to take the README screenshots. */
private class Demo(
    val state: ConnectionState?,
    val showSettings: Boolean,
    val showHistory: Boolean,
    val showShare: Boolean,
    val showSpeed: Boolean,
    val showHelp: Boolean,
    val speedResult: Boolean,
    val showWelcome: Boolean,
    val screen: String?,
) {
    companion object {
        fun from(intent: android.content.Intent, context: android.content.Context): Demo? {
            val stateName = intent.getStringExtra("demoState") ?: return null
            demoClock = true
            // The main colour for this screenshot (blue unless asked).
            (runCatching { Accent.valueOf(intent.getStringExtra("demoAccent") ?: "BLUE") }.getOrNull() ?: Accent.BLUE).save(context)
            intent.getStringExtra("demoStudentId")?.let {
                Credentials.setStudentId(context, it)
                Credentials.setPassword(context, "password")
            }
            val state = when (stateName) {
                "working" -> ConnectionState.Working
                "connected" -> ConnectionState.Connected(context.getString(R.string.result_signed_in))
                "failed" -> ConnectionState.Failed(LoginError.StillOffline.describe(context))
                else -> ConnectionState.Idle
            }
            val screen = intent.getStringExtra("demoScreen")
            // Sign-ins to fill the history and the main page's numbers in screenshots.
            History.seedDemo(context)
            if (screen == "speedHistory") SpeedHistory.seedDemo(context)
            if (intent.getBooleanExtra("demoNotify", false)) AutoLogin.notifySignedIn(context)
            return Demo(
                state,
                showSettings = screen in setOf("settings", "history", "share"),
                showHistory = screen == "history",
                showShare = screen == "share",
                showSpeed = screen == "speed",
                showHelp = screen == "howto",
                speedResult = intent.hasExtra("demoSpeed") || screen == "speed",
                showWelcome = screen == "welcome",
                screen = screen,
            )
        }
    }
}

/** How deep a screen sits, so moving deeper slides in from the right and back slides out to it. */
private fun depth(screen: Int) = when (screen) {
    0 -> 0 // Main
    5 -> 1 // How to Use, which can lead on to Settings
    1 -> 2 // Settings
    8 -> 4 // Speed History, from the Speed Test
    else -> 3 // History, Share Setup, Speed Test, Check Services, Stats
}
