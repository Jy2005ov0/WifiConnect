package com.wificonnect.app

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.text.format.DateUtils
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.delay
import java.net.Inet4Address

/** TapIn's pages: a navigation bar that stays at the bottom (Lecture 3: fixed navigation). */
private enum class TapInTab(val title: Int, val icon: ImageVector) {
    HOME(R.string.tab_home, Icons.Rounded.Home),
    TOOLS(R.string.tab_tools, Icons.Rounded.Speed),
    ACTIVITY(R.string.tab_activity, Icons.Rounded.BarChart),
    SETTINGS(R.string.settings_title, Icons.Rounded.Settings),
}

/** A page opened from Tools or Activity, over the tabs, with its own back arrow. */
private enum class TapInPage { SPEED, SERVICES, SPOTS, HOWTO, SHARE, HISTORY }

/**
 * TapIn: the same app with the layout from UCCD3223 Lecture 3 (User Interface Design).
 * Home does one job, extras move to Tools, numbers to Activity.
 */
@Composable
fun TapInApp(
    model: ConnectionViewModel,
    speedTest: SpeedTestViewModel,
    appearance: Appearance,
    onAppearanceChange: (Appearance) -> Unit,
    accent: Accent,
    onAccentChange: (Accent) -> Unit,
    onLanguageChange: (AppLanguage) -> Unit,
    onImport: (SharedSetup) -> Unit,
    demoScreen: String?,
    isDemo: Boolean,
) {
    val context = LocalContext.current
    var tab by rememberSaveable { mutableStateOf(
        when (demoScreen) { "tools" -> TapInTab.TOOLS; "activity" -> TapInTab.ACTIVITY; "settings" -> TapInTab.SETTINGS; else -> TapInTab.HOME }
    ) }
    var page by rememberSaveable { mutableStateOf<TapInPage?>(null) }
    var version by remember { mutableIntStateOf(0) }
    // The welcome page shows once, on the first launch (Lecture 3: remove unnecessary steps).
    val prefs = remember { context.getSharedPreferences("settings", Context.MODE_PRIVATE) }
    var showWelcome by rememberSaveable { mutableStateOf(
        if (isDemo) demoScreen == "welcome" else !prefs.getBoolean("tapInWelcomed", false)
    ) }

    LifecycleResumeEffect(Unit) {
        if (!isDemo) model.catchUp()
        onPauseOrDispose { }
    }
    // Lets TapIn tell you when you've been logged out, or signed in on arrival.
    val notifications = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.RequestPermission(),
    ) { }
    fun askForNotifications() {
        if (android.os.Build.VERSION.SDK_INT >= 33 && !isDemo &&
            androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.POST_NOTIFICATIONS) !=
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) notifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
    }

    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        val open = page
        if (open != null) {
            val back: () -> Unit = { page = null; version++ }
            when (open) {
                TapInPage.SPEED -> SpeedTestScreen(speedTest, onBack = back, onOpenHistory = { page = TapInPage.SPOTS })
                TapInPage.SERVICES -> ServiceCheckScreen(onBack = back, demo = isDemo)
                TapInPage.SPOTS -> SpeedHistoryScreen(onBack = back)
                TapInPage.HOWTO -> HowToScreen(
                    hasCredentials = Credentials.isConfigured(context),
                    onBack = back,
                    onOpenSettings = { page = null; tab = TapInTab.SETTINGS },
                )
                TapInPage.SHARE -> ShareSetupScreen(onBack = back, onImport = onImport)
                TapInPage.HISTORY -> HistoryScreen(onBack = back)
            }
        } else {
            Scaffold(
                containerColor = MaterialTheme.colorScheme.background,
                bottomBar = {
                    NavigationBar(containerColor = MaterialTheme.colorScheme.surfaceContainer) {
                        TapInTab.entries.forEach { item ->
                            NavigationBarItem(
                                selected = tab == item,
                                onClick = { tab = item; version++ },
                                icon = { Icon(item.icon, contentDescription = null) },
                                label = { Text(stringResource(item.title)) },
                            )
                        }
                    }
                },
            ) { padding ->
                Box(Modifier.fillMaxSize().padding(padding)) {
                    key(version) {
                        when (tab) {
                            TapInTab.HOME -> TapInHome(model, speedTest, onAddAccount = { tab = TapInTab.SETTINGS })
                            TapInTab.TOOLS -> TapInTools(speedTest) { page = it }
                            TapInTab.ACTIVITY -> TapInActivity { page = TapInPage.HISTORY }
                            TapInTab.SETTINGS -> SettingsScreen(
                                appearance = appearance,
                                onAppearanceChange = onAppearanceChange,
                                accent = accent,
                                onAccentChange = onAccentChange,
                                onLanguageChange = onLanguageChange,
                                onOpenHistory = { page = TapInPage.HISTORY },
                                onOpenShare = { page = TapInPage.SHARE },
                                onDone = { tab = TapInTab.HOME; version++ },
                            )
                        }
                    }
                }
            }
        }
        if (showWelcome) {
            WelcomeScreen(onFinish = {
                prefs.edit().putBoolean("tapInWelcomed", true).apply()
                showWelcome = false
                if (!Credentials.isConfigured(context)) tab = TapInTab.SETTINGS
                askForNotifications()
            })
        }
    }
}

/** Readable colours: at least 4.5:1 contrast for words (Lecture 3: contrast ratio). */
private object TapInColors {
    val orange = Color(0xFFC25E00)
    fun strong(accent: Accent) = when (accent) {
        Accent.BLUE -> Color(0xFF0066D6)
        Accent.GREEN -> Color(0xFF1E7B34)
        Accent.PURPLE -> Color(0xFF7D3AB3)
        Accent.ORANGE -> orange
        Accent.PINK -> Color(0xFFC71A52)
    }

    @Composable
    fun secondary(): Color =
        if (MaterialTheme.colorScheme.background.luminance() < 0.5f) Color(0xFFC7C7CC) else Color(0xFF45454A)
}

/**
 * Home does one job: whether you're online, and a full-width Connect / Disconnect button at
 * the bottom where the thumb rests (Lecture 3: purpose, buttons, thumb zone).
 */
@Composable
private fun TapInHome(model: ConnectionViewModel, speedTest: SpeedTestViewModel, onAddAccount: () -> Unit) {
    val context = LocalContext.current
    val state = model.state
    val hasCredentials = Credentials.isConfigured(context)
    val settings = remember { PortalSettings.load(context) }
    val accent = remember { Accent.load(context) }
    val dark = MaterialTheme.colorScheme.background.luminance() < 0.5f
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(30_000)
            now = System.currentTimeMillis()
        }
    }
    val history = remember(state, now) { History.load(context) }
    val ip = remember(state, now) { tapInWifiIp(context) }
    val tint by animateColorAsState(
        when (state) {
            is ConnectionState.Connected -> Green
            is ConnectionState.Failed -> Orange
            ConnectionState.SignedOut -> Color.Gray
            else -> MaterialTheme.colorScheme.primary
        },
        tween(500), label = "tint",
    )

    Column(Modifier.fillMaxSize()) {
        Column(
            Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp),
        ) {
            Text(
                stringResource(R.string.main_title),
                style = MaterialTheme.typography.headlineLarge,
                fontWeight = FontWeight.ExtraBold,
                letterSpacing = (-0.02).em,
                modifier = Modifier.padding(top = 24.dp),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 10.dp)) {
                TapInChip(Icons.Rounded.Wifi, settings.wifiName.ifEmpty { stringResource(R.string.not_set) }, stringResource(R.string.row_network))
                TapInChip(Icons.Rounded.Badge, Credentials.studentId(context).ifEmpty { stringResource(R.string.not_set) }, stringResource(R.string.row_student_id))
            }

            // The status card.
            Surface(
                shape = RoundedCornerShape(28.dp),
                color = MaterialTheme.colorScheme.surfaceContainer,
                modifier = Modifier.fillMaxWidth().padding(top = 16.dp).widthIn(max = 520.dp),
            ) {
                Column(Modifier.padding(22.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    StatusDisc(state, tint)
                    Text(
                        title(state, hasCredentials),
                        style = MaterialTheme.typography.headlineMedium,
                        fontWeight = FontWeight.ExtraBold,
                        letterSpacing = (-0.02).em,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.padding(top = 16.dp),
                    )
                    Text(
                        detail(state, hasCredentials),
                        style = MaterialTheme.typography.bodyMedium,
                        color = TapInColors.secondary(),
                        textAlign = TextAlign.Center,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                    if (state is ConnectionState.Connected) {
                        val since = history.firstOrNull { it.result == HistoryEntry.Result.SIGNED_IN }?.time
                        val week = history.count { it.result == HistoryEntry.Result.SIGNED_IN && it.time > now - 7 * 24 * 3_600_000L }
                        Row(Modifier.fillMaxWidth().padding(top = 18.dp)) {
                            Fact(since?.let { duration(now - it) } ?: "–", stringResource(R.string.stat_online_for), Modifier.weight(1f))
                            Fact(speedTest.download?.let { "${SpeedTestViewModel.format(it)} Mbps" } ?: "–", stringResource(R.string.tapin_last_speed), Modifier.weight(1f))
                            Fact(week.toString(), stringResource(R.string.this_week), Modifier.weight(1f))
                        }
                    }
                }
            }

            // What's happening while signing in, step by step (Lecture 3: feedback within a second).
            AnimatedVisibility(state == ConnectionState.Working) {
                StepsCard(Credentials.studentId(context))
            }
            Spacer(Modifier.height(16.dp))
        }

        // The big button, in the easy thumb zone, with the IP above it.
        Column(
            Modifier
                .fillMaxWidth()
                .background(MaterialTheme.colorScheme.background)
                .padding(horizontal = 20.dp, vertical = 10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            if (ip != null && state != ConnectionState.Working) {
                val clipboard = LocalClipboardManager.current
                var copied by remember { mutableStateOf(false) }
                LaunchedEffect(copied) {
                    if (copied) {
                        delay(1500)
                        copied = false
                    }
                }
                Text(
                    if (copied) stringResource(R.string.history_copied) else stringResource(R.string.tapin_ip, ip),
                    style = MaterialTheme.typography.bodySmall,
                    color = TapInColors.secondary(),
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .clickable {
                            clipboard.setText(AnnotatedString(ip))
                            copied = true
                        }
                        .padding(6.dp),
                )
            }
            val (label, icon) = when {
                !hasCredentials -> stringResource(R.string.button_add_student_id) to Icons.Rounded.PersonAdd
                state == ConnectionState.Working -> stringResource(R.string.cancel) to Icons.Rounded.Close
                state is ConnectionState.Connected -> stringResource(R.string.button_disconnect) to Icons.Rounded.PowerSettingsNew
                state is ConnectionState.Failed -> stringResource(R.string.button_try_again) to Icons.Rounded.Refresh
                else -> stringResource(R.string.button_connect) to Icons.Rounded.Wifi
            }
            val (background, foreground) = when {
                !hasCredentials -> TapInColors.strong(accent) to Color.White
                state == ConnectionState.Working -> MaterialTheme.colorScheme.surfaceContainerHighest to MaterialTheme.colorScheme.onSurface
                state is ConnectionState.Connected -> (if (dark) Color(0xFFEBEBF0) else Color(0xFF1C1C1E)) to (if (dark) Color.Black else Color.White)
                state is ConnectionState.Failed -> TapInColors.orange to Color.White
                else -> TapInColors.strong(accent) to Color.White
            }
            Button(
                onClick = {
                    when {
                        !hasCredentials -> onAddAccount()
                        state == ConnectionState.Working -> model.cancel()
                        state is ConnectionState.Connected || (state as? ConnectionState.Failed)?.signingOut == true -> model.signOut()
                        else -> model.connect()
                    }
                },
                shape = RoundedCornerShape(20.dp),
                colors = ButtonDefaults.buttonColors(containerColor = background, contentColor = foreground),
                modifier = Modifier.fillMaxWidth().widthIn(max = 520.dp).heightIn(min = 60.dp),
            ) {
                Icon(icon, contentDescription = null)
                Spacer(Modifier.width(10.dp))
                Text(label, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            }
        }
    }
}

@Composable
private fun StatusDisc(state: ConnectionState, tint: Color) {
    val step = SignInProgress.step
    val fill by animateFloatAsState(
        if (state == ConnectionState.Working) ((step?.ordinal ?: 0) + 1) / 3f else 0f, tween(400), label = "ring",
    )
    Box(contentAlignment = Alignment.Center, modifier = Modifier.size(150.dp)) {
        Box(Modifier.size(150.dp).clip(CircleShape).background(tint.copy(alpha = 0.12f)))
        if (state == ConnectionState.Working) {
            Canvas(Modifier.size(142.dp)) {
                drawArc(tint, startAngle = -90f, sweepAngle = 360f * fill, useCenter = false,
                    style = Stroke(width = 8.dp.toPx(), cap = StrokeCap.Round), topLeft = Offset.Zero)
            }
        }
        Box(Modifier.size(100.dp).clip(CircleShape).background(tint))
        Icon(
            when (state) {
                is ConnectionState.Connected -> Icons.Rounded.Check
                is ConnectionState.Failed, ConnectionState.SignedOut -> Icons.Rounded.WifiOff
                else -> Icons.Rounded.Wifi
            },
            contentDescription = null,
            tint = Color.White,
            modifier = Modifier.size(46.dp),
        )
    }
}

@Composable
private fun StepsCard(studentId: String) {
    val current = SignInProgress.step ?: SignInProgress.Step.FINDING
    fun phase(step: SignInProgress.Step) = when {
        step.ordinal < current.ordinal -> 0
        step == current -> 1
        else -> 2
    }
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surfaceContainer,
        modifier = Modifier.fillMaxWidth().padding(top = 16.dp),
    ) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
            StepRow(
                phase(SignInProgress.Step.FINDING),
                stringResource(if (current.ordinal > 0) R.string.step_found else R.string.step_finding),
                SignInProgress.portal ?: stringResource(R.string.step_finding_detail),
            )
            Divider()
            StepRow(phase(SignInProgress.Step.SIGNING_IN), stringResource(R.string.step_signing, studentId), stringResource(R.string.step_signing_detail))
            Divider()
            StepRow(phase(SignInProgress.Step.CHECKING), stringResource(R.string.step_checking), stringResource(R.string.step_checking_detail))
        }
    }
}

/** [phase]: 0 done, 1 in progress, 2 waiting. */
@Composable
private fun StepRow(phase: Int, title: String, detail: String) {
    val done = stringResource(R.string.guide_completed)
    val progress = stringResource(R.string.in_progress)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 12.dp)
            .semantics(mergeDescendants = true) { stateDescription = if (phase == 0) done else if (phase == 1) progress else "" },
    ) {
        Box(contentAlignment = Alignment.Center, modifier = Modifier.size(30.dp)) {
            when (phase) {
                0 -> {
                    Box(Modifier.size(28.dp).clip(CircleShape).background(Green))
                    Icon(Icons.Rounded.Check, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                }
                1 -> CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.5.dp)
                else -> Box(Modifier.size(26.dp).border(2.dp, MaterialTheme.colorScheme.outlineVariant, CircleShape))
            }
        }
        Spacer(Modifier.width(14.dp))
        Column {
            Text(title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold,
                color = if (phase == 2) TapInColors.secondary() else MaterialTheme.colorScheme.onSurface)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = TapInColors.secondary())
        }
    }
}

@Composable
private fun TapInChip(icon: ImageVector, text: String, label: String) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(MaterialTheme.colorScheme.surfaceContainer)
            .padding(horizontal = 12.dp, vertical = 7.dp),
    ) {
        Icon(icon, contentDescription = label, tint = TapInColors.secondary(), modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text(text, style = MaterialTheme.typography.labelLarge, color = TapInColors.secondary(), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun Fact(value: String, label: String, modifier: Modifier) {
    Column(modifier.semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.ExtraBold, maxLines = 1)
        Text(label, style = MaterialTheme.typography.labelMedium, color = TapInColors.secondary(), maxLines = 1)
    }
}

@Composable
private fun title(state: ConnectionState, hasCredentials: Boolean) = stringResource(
    when (state) {
        ConnectionState.Idle -> if (hasCredentials) R.string.status_ready else R.string.status_welcome
        ConnectionState.Working -> R.string.status_signing_in
        is ConnectionState.Connected -> R.string.status_connected
        is ConnectionState.Failed -> if (state.signingOut) R.string.status_sign_out_failed else R.string.status_failed
        ConnectionState.SignedOut -> R.string.status_signed_out
    }
)

@Composable
private fun detail(state: ConnectionState, hasCredentials: Boolean) = when (state) {
    ConnectionState.Idle -> stringResource(if (hasCredentials) R.string.tapin_ready_detail else R.string.status_welcome_detail)
    ConnectionState.Working -> stringResource(R.string.step_of, (SignInProgress.step?.ordinal ?: 0) + 1)
    is ConnectionState.Connected -> state.message
    is ConnectionState.Failed -> state.message
    ConnectionState.SignedOut -> stringResource(R.string.status_signed_out_detail)
}

@Composable
private fun duration(ms: Long): String {
    val minutes = (ms.coerceAtLeast(0) / 60_000).toInt()
    return if (minutes < 60) stringResource(R.string.minutes_short, minutes)
    else stringResource(R.string.hours_minutes_short, minutes / 60, minutes % 60)
}

private fun tapInWifiIp(context: Context): String? {
    val network = PortalLogin.wifiNetwork(context) ?: return null
    val cm = context.getSystemService(ConnectivityManager::class.java)
    return cm.getLinkProperties(network)?.linkAddresses
        ?.map { it.address }
        ?.firstOrNull { it is Inet4Address && !it.isLoopbackAddress }
        ?.hostAddress
}

/** The extras, moved off Home into one list (Lecture 3: limit choices; consistency). */
@Composable
private fun TapInTools(speedTest: SpeedTestViewModel, open: (TapInPage) -> Unit) {
    val context = LocalContext.current
    val best = remember { SpeedHistory.bestSpots(SpeedHistory.load(context)).firstOrNull() }
    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp),
    ) {
        Text(
            stringResource(R.string.tab_tools),
            style = MaterialTheme.typography.headlineLarge,
            fontWeight = FontWeight.ExtraBold,
            letterSpacing = (-0.02).em,
            modifier = Modifier.padding(top = 24.dp, start = 4.dp),
        )
        Section(header = stringResource(R.string.tapin_check_wifi), footer = null) {
            ToolRow(Icons.Rounded.Speed, Orange, stringResource(R.string.speedtest_title),
                speedTest.summary?.let { stringResource(R.string.tapin_last, it) } ?: stringResource(R.string.tapin_speed_detail)) { open(TapInPage.SPEED) }
            Divider()
            ToolRow(Icons.Rounded.Checklist, Blue, stringResource(R.string.tile_services_detail), stringResource(R.string.tapin_services_detail)) { open(TapInPage.SERVICES) }
            Divider()
            ToolRow(Icons.Rounded.Place, Green, stringResource(R.string.tapin_best_spots),
                best?.let { stringResource(R.string.tapin_best_spot, it.place, SpeedTestViewModel.format(it.download)) }
                    ?: stringResource(R.string.tapin_spots_empty)) { open(TapInPage.SPOTS) }
        }
        Section(header = stringResource(R.string.history_help), footer = null) {
            ToolRow(Icons.Rounded.QuestionMark, Indigo, stringResource(R.string.guide_title), stringResource(R.string.tapin_howto_detail)) { open(TapInPage.HOWTO) }
            Divider()
            ToolRow(Icons.Rounded.QrCode2, Color(0xFFFF2D55), stringResource(R.string.share_title), stringResource(R.string.tile_share_detail)) { open(TapInPage.SHARE) }
        }
        Spacer(Modifier.height(24.dp))
    }
}

@Composable
private fun ToolRow(icon: ImageVector, color: Color, title: String, detail: String, onClick: () -> Unit) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .heightIn(min = 64.dp)
            .padding(horizontal = 14.dp, vertical = 10.dp),
    ) {
        IconBadge(icon, color, size = 38)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = TapInColors.secondary(), maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, contentDescription = null, tint = MaterialTheme.colorScheme.outline)
    }
}

/** Numbers, with the sign-in history one tap away. */
@Composable
private fun TapInActivity(openHistory: () -> Unit) {
    Box(Modifier.fillMaxSize()) {
        StatsScreen(onBack = {}, showBack = false, title = stringResource(R.string.tab_activity))
        TextButton(
            onClick = openHistory,
            modifier = Modifier.align(Alignment.TopEnd).padding(top = 8.dp, end = 8.dp),
        ) {
            Icon(Icons.Rounded.History, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text(stringResource(R.string.history_title))
        }
    }
}
