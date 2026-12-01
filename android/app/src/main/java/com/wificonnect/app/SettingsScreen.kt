package com.wificonnect.app

import androidx.compose.material.icons.rounded.AccountCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.PersonAdd
import androidx.compose.foundation.layout.width
import androidx.compose.ui.graphics.luminance
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.foundation.background
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.widthIn
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.text.style.TextOverflow
import androidx.activity.compose.BackHandler
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.core.app.ActivityCompat
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.rememberLauncherForActivityResult
import android.net.Uri
import android.content.Context
import android.content.Intent
import android.app.Activity
import android.Manifest
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.UnfoldMore
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.CenterAlignedTopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.fragment.app.FragmentActivity
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    appearance: Appearance,
    onAppearanceChange: (Appearance) -> Unit,
    accent: Accent,
    onAccentChange: (Accent) -> Unit,
    onLanguageChange: (AppLanguage) -> Unit,
    onOpenHistory: () -> Unit,
    onOpenShare: () -> Unit,
    onDone: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var studentId by remember { mutableStateOf(Credentials.studentId(context)) }
    var password by remember { mutableStateOf(Credentials.password(context)) }
    var showPassword by remember { mutableStateOf(false) }
    var settings by remember { mutableStateOf(PortalSettings.load(context)) }
    var detecting by remember { mutableStateOf(false) }
    var detectMessage by remember { mutableStateOf<String?>(null) }
    var others by remember { mutableStateOf(Accounts.others(context)) }
    /** The password when Settings opened, to notice a change for the password reminder. */
    var originalPassword by remember { mutableStateOf(password) }

    fun save() {
        Credentials.setStudentId(context, studentId.trim())
        Credentials.setPassword(context, password)
        settings.save(context)
        AutoLogin.sync(context)
        SignInStatus.refreshSurfaces(context)
        if (!settings.onlineTimer) OnlineTimer.hide(context)
        if (password.isNotEmpty() && password != originalPassword) {
            originalPassword = password
            PasswordReminder.passwordChanged(context)
        } else {
            PasswordReminder.schedule(context)
        }
    }

    fun saveAndClose() {
        save()
        onDone()
    }

    BackHandler { saveAndClose() }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            CenterAlignedTopAppBar(
                title = { Text(stringResource(R.string.settings_title), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = {
                    IconButton(onClick = ::saveAndClose) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = stringResource(R.string.back))
                    }
                },
                actions = {
                    TextButton(onClick = ::saveAndClose) {
                        Text(stringResource(R.string.done), fontWeight = FontWeight.SemiBold)
                    }
                },
                colors = TopAppBarDefaults.centerAlignedTopAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp),
        ) {
            Section(
                header = stringResource(R.string.settings_account),
                footer = stringResource(R.string.settings_account_footer),
            ) {
                PlainField(studentId, { studentId = it }, stringResource(R.string.row_student_id))
                Divider()
                PlainField(
                    value = password,
                    onValueChange = { password = it },
                    placeholder = stringResource(R.string.password),
                    keyboardType = KeyboardType.Password,
                    visualTransformation = if (showPassword) VisualTransformation.None else PasswordVisualTransformation(),
                    trailing = {
                        IconButton(onClick = { showPassword = !showPassword }) {
                            Icon(
                                if (showPassword) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                                contentDescription = stringResource(if (showPassword) R.string.hide_password else R.string.show_password),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    },
                )
                others.forEach { account ->
                    Divider()
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                save()
                                Accounts.switchTo(context, account)
                                studentId = Credentials.studentId(context)
                                password = Credentials.password(context)
                                originalPassword = password
                                others = Accounts.others(context)
                            }
                            .padding(start = 16.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
                    ) {
                        Icon(Icons.Rounded.AccountCircle, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        Spacer(Modifier.width(12.dp))
                        Text(account.studentId, modifier = Modifier.weight(1f))
                        Text(stringResource(R.string.account_switch), color = MaterialTheme.colorScheme.primary)
                        IconButton(onClick = {
                            Accounts.remove(context, account)
                            others = Accounts.others(context)
                        }) {
                            Icon(Icons.Rounded.Close, contentDescription = stringResource(R.string.account_remove), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
                Divider()
                TextButton(
                    onClick = {
                        save()
                        Accounts.keepCurrentAndStartNew(context)
                        studentId = ""
                        password = ""
                        originalPassword = ""
                        others = Accounts.others(context)
                    },
                    enabled = studentId.isNotBlank() && password.isNotEmpty(),
                    modifier = Modifier.padding(horizontal = 4.dp),
                ) {
                    Icon(Icons.Rounded.PersonAdd, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.account_add))
                }
            }
            Text(
                stringResource(R.string.accounts_footer),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 2.dp),
            )

            Section(header = stringResource(R.string.reminder_title_section), footer = stringResource(R.string.reminder_footer), card = false) {
                val options = listOf(0 to R.string.reminder_never, 90 to R.string.reminder_90, 180 to R.string.reminder_180)
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    options.forEachIndexed { index, (days, label) ->
                        SegmentedButton(
                            selected = settings.passwordReminderDays == days,
                            onClick = { settings = settings.copy(passwordReminderDays = days) },
                            shape = SegmentedButtonDefaults.itemShape(index, options.size),
                            icon = {},
                        ) { Text(stringResource(label), maxLines = 1) }
                    }
                }
            }

            Section(
                header = stringResource(R.string.settings_school_wifi),
                footer = stringResource(R.string.settings_school_wifi_footer),
            ) {
                PlainField(settings.wifiName, { settings = settings.copy(wifiName = it) }, stringResource(R.string.network_name))
            }

            Section(
                header = stringResource(R.string.settings_automatic),
                footer = stringResource(R.string.settings_automatic_footer) + " " +
                    stringResource(R.string.setting_stay_signed_in_footer),
            ) {
                SwitchRow(stringResource(R.string.setting_auto_login), settings.autoLogin) { settings = settings.copy(autoLogin = it) }
                Divider()
                SwitchRow(stringResource(R.string.setting_stay_signed_in), settings.staySignedIn) {
                    settings = settings.copy(staySignedIn = it)
                }
                Divider()
                SwitchRow(stringResource(R.string.setting_notify), settings.notifyOnConnect) {
                    settings = settings.copy(notifyOnConnect = it)
                }
                Divider()
                WifiCheckRow(settings.wifiName)
            }

            Section(header = stringResource(R.string.alerts_title), footer = stringResource(R.string.alerts_footer)) {
                SwitchRow(stringResource(R.string.alert_logged_out), settings.alertLoggedOut) {
                    settings = settings.copy(alertLoggedOut = it)
                }
                Divider()
                SwitchRow(stringResource(R.string.online_timer_notification), settings.onlineTimer) {
                    settings = settings.copy(onlineTimer = it)
                }
            }

            val activity = context as? FragmentActivity
            Section(header = stringResource(R.string.lock_section), footer = stringResource(R.string.lock_footer)) {
                SwitchRow(stringResource(R.string.lock_title), settings.requireUnlock) { enabled ->
                    // Turning the lock on or off needs the same unlock.
                    val confirm = context.getString(R.string.lock_confirm)
                    if (activity == null) {
                        settings = settings.copy(requireUnlock = enabled)
                    } else {
                        AppLock.authenticate(activity, confirm) { ok ->
                            if (ok) settings = settings.copy(requireUnlock = enabled)
                        }
                    }
                }
            }

            Section(header = stringResource(R.string.history_help), footer = null) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable {
                            save()
                            onOpenHistory()
                        }
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                ) {
                    Text(stringResource(R.string.history_title), modifier = Modifier.weight(1f))
                    Icon(
                        Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.outline,
                    )
                }
                Divider()
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable {
                            save()
                            onOpenShare()
                        }
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                ) {
                    Text(stringResource(R.string.share_with_friends), modifier = Modifier.weight(1f))
                    Icon(
                        Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.outline,
                    )
                }
            }

            Section(header = stringResource(R.string.appearance), footer = stringResource(R.string.accent_footer), card = false) {
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    Appearance.entries.forEachIndexed { index, option ->
                        SegmentedButton(
                            selected = appearance == option,
                            onClick = { onAppearanceChange(option) },
                            shape = SegmentedButtonDefaults.itemShape(index, Appearance.entries.size),
                            icon = {},
                        ) { Icon(option.icon, contentDescription = stringResource(option.title), modifier = Modifier.size(20.dp)) }
                    }
                }
                AccentRow(accent, onAccentChange)
            }

            Section(header = stringResource(R.string.welcome_page), footer = stringResource(R.string.welcome_show_footer)) {
                SwitchRow(stringResource(R.string.welcome_show), settings.showWelcome) {
                    settings = settings.copy(showWelcome = it)
                }
            }

            Section(header = stringResource(R.string.language), footer = null) {
                val language = remember { AppLanguage.current(context) }
                var choosing by remember { mutableStateOf(false) }
                Box {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { choosing = true }
                            .padding(horizontal = 16.dp, vertical = 14.dp),
                    ) {
                        Text(stringResource(R.string.language), modifier = Modifier.weight(1f))
                        Text(language.label(), color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Icon(
                            Icons.Rounded.UnfoldMore,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.outline,
                            modifier = Modifier.padding(start = 4.dp).size(18.dp),
                        )
                    }
                    DropdownMenu(
                        expanded = choosing,
                        onDismissRequest = { choosing = false },
                    ) {
                        AppLanguage.entries.forEach { option ->
                            DropdownMenuItem(
                                text = { Text(option.label()) },
                                trailingIcon = {
                                    if (option == language) Icon(
                                        Icons.Rounded.Check,
                                        contentDescription = stringResource(R.string.selected),
                                        tint = MaterialTheme.colorScheme.primary,
                                    )
                                },
                                onClick = {
                                    choosing = false
                                    if (option != language) {
                                        save() // Keep anything typed: the screen reloads in the new language.
                                        onLanguageChange(option)
                                    }
                                },
                            )
                        }
                    }
                }
            }

            Section(
                header = stringResource(R.string.settings_login_page),
                footer = detectMessage
                    ?: stringResource(R.string.settings_login_page_footer),
            ) {
                SwitchRow(stringResource(R.string.setting_manual_login_page), settings.useCustomPortal) {
                    settings = settings.copy(useCustomPortal = it)
                }
                if (settings.useCustomPortal) {
                    Divider()
                    LabeledField(stringResource(R.string.field_url), settings.loginUrl, "/login", KeyboardType.Uri) {
                        settings = settings.copy(loginUrl = it)
                    }
                    Divider()
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                    ) {
                        Text(stringResource(R.string.field_method), modifier = Modifier.weight(1f))
                        SingleChoiceSegmentedButtonRow {
                            listOf("POST", "GET").forEachIndexed { index, method ->
                                SegmentedButton(
                                    selected = settings.method == method,
                                    onClick = { settings = settings.copy(method = method) },
                                    shape = SegmentedButtonDefaults.itemShape(index, 2),
                                    icon = {},
                                ) { Text(method) }
                            }
                        }
                    }
                    Divider()
                    LabeledField(stringResource(R.string.field_id), settings.usernameField, "username") {
                        settings = settings.copy(usernameField = it)
                    }
                    Divider()
                    LabeledField(stringResource(R.string.field_password), settings.passwordField, "password") {
                        settings = settings.copy(passwordField = it)
                    }
                    Divider()
                    LabeledField(stringResource(R.string.field_sign_out), settings.signOutUrl, "/logout", KeyboardType.Uri) {
                        settings = settings.copy(signOutUrl = it)
                    }
                    Divider()
                    PlainField(
                        value = settings.extraFields,
                        onValueChange = { settings = settings.copy(extraFields = it) },
                        placeholder = stringResource(R.string.field_extra),
                        singleLine = false,
                        monospace = true,
                    )
                }
                Divider()
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    TextButton(
                        enabled = !detecting,
                        onClick = {
                            detecting = true
                            scope.launch {
                                detectMessage = try {
                                    val wifi = PortalLogin.wifiNetwork(context) ?: throw LoginError.NotOnWiFi
                                    val form = PortalLogin(wifi).detectForm()
                                    if (form == null) {
                                        context.getString(R.string.detect_already_online)
                                    } else {
                                        // Save a path rather than this building's address, so it also works in other blocks.
                                        val url = form.action
                                        val loginUrl = if (url.host == form.pageUrl.host) {
                                            url.path.ifEmpty { "/" } + (url.query?.let { "?$it" } ?: "")
                                        } else {
                                            url.toString()
                                        }
                                        settings = settings.copy(
                                            loginUrl = loginUrl,
                                            method = form.method,
                                            usernameField = form.usernameField ?: settings.usernameField,
                                            passwordField = form.passwordField ?: settings.passwordField,
                                        )
                                        if (settings.useCustomPortal) {
                                            context.getString(R.string.detect_found_updated, url.host)
                                        } else {
                                            context.getString(R.string.detect_found, url.host)
                                        }
                                    }
                                } catch (e: LoginError) {
                                    e.describe(context)
                                }
                                detecting = false
                            }
                        },
                        modifier = Modifier.padding(horizontal = 4.dp),
                    ) { Text(stringResource(R.string.detect_login_page)) }
                    Spacer(Modifier.weight(1f))
                    if (detecting) {
                        CircularProgressIndicator(
                            strokeWidth = 2.dp,
                            modifier = Modifier
                                .padding(end = 16.dp)
                                .size(18.dp),
                        )
                    }
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun AppLanguage.label() =
    if (this == AppLanguage.SYSTEM) stringResource(R.string.language_system) else nativeName

/** A grouped, rounded section like iOS Settings. */
@Composable
internal fun Section(
    header: String,
    footer: String?,
    card: Boolean = true,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(Modifier.padding(top = 20.dp)) {
        if (header.isNotEmpty()) Text(
            header.uppercase(),
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(start = 16.dp, bottom = 6.dp),
        )
        if (card) {
            Surface(
                shape = RoundedCornerShape(26.dp),
                color = MaterialTheme.colorScheme.surfaceContainer,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(verticalArrangement = Arrangement.Center, content = content)
            }
        } else {
            Column(content = content)
        }
        if (footer != null) {
            Text(
                footer,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp),
            )
        }
    }
}

/**
 * "Only on School Wi-Fi": automatic sign-in checks the Wi-Fi name first, which Android only
 * shares with location access and Location on. Asks for whichever is missing.
 */
@Composable
private fun WifiCheckRow(wifiName: String) {
    val context = LocalContext.current
    var check by remember { mutableStateOf(WifiName.check(context)) }
    LifecycleResumeEffect(Unit) {
        check = WifiName.check(context)
        onPauseOrDispose { }
    }
    val prefs = remember { context.getSharedPreferences("settings", Context.MODE_PRIVATE) }
    fun openAppSettings() = context.startActivity(
        Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
    )
    // Android stops showing its permission dialog after you decline twice; then the app's
    // page in Settings is the only place left to allow it.
    fun requestOrOpenSettings(launch: () -> Unit, permission: String, key: String) {
        val activity = context as? Activity
        val askedBefore = prefs.getBoolean(key, false)
        if (askedBefore && activity != null && !ActivityCompat.shouldShowRequestPermissionRationale(activity, permission)) {
            openAppSettings()
        } else {
            prefs.edit().putBoolean(key, true).apply()
            launch()
        }
    }
    val foreground = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        check = WifiName.check(context)
    }
    val background = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        check = WifiName.check(context)
    }
    val name = wifiName.trim().ifEmpty { PortalSettings.DEFAULT_WIFI_NAME }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.padding(start = 16.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
    ) {
        Column(Modifier.weight(1f)) {
            Text(stringResource(R.string.wifi_check_title))
            Text(
                when (check) {
                    WifiName.Check.ON -> stringResource(R.string.wifi_check_on, name)
                    WifiName.Check.NEEDS_PERMISSION -> stringResource(R.string.wifi_check_needs_permission, name)
                    WifiName.Check.NEEDS_BACKGROUND -> stringResource(R.string.wifi_check_needs_background)
                    WifiName.Check.LOCATION_OFF -> stringResource(R.string.wifi_check_location_off)
                },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        when (check) {
            WifiName.Check.ON -> Icon(
                Icons.Rounded.CheckCircle,
                contentDescription = stringResource(R.string.on),
                tint = Color(0xFF34C759),
                modifier = Modifier.padding(start = 8.dp),
            )
            WifiName.Check.NEEDS_PERMISSION -> TextButton(onClick = {
                requestOrOpenSettings(
                    { foreground.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)) },
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    "askedLocation",
                )
            }) { Text(stringResource(R.string.wifi_check_allow)) }
            WifiName.Check.NEEDS_BACKGROUND -> TextButton(onClick = {
                // On Android 11+ this opens the app's location page, where you choose "Allow all the time".
                requestOrOpenSettings(
                    { background.launch(Manifest.permission.ACCESS_BACKGROUND_LOCATION) },
                    Manifest.permission.ACCESS_BACKGROUND_LOCATION,
                    "askedBackgroundLocation",
                )
            }) { Text(stringResource(R.string.wifi_check_allow)) }
            WifiName.Check.LOCATION_OFF -> TextButton(onClick = {
                context.startActivity(Intent(android.provider.Settings.ACTION_LOCATION_SOURCE_SETTINGS))
            }) { Text(stringResource(R.string.wifi_check_turn_on)) }
        }
    }
}

@Composable
internal fun Divider() {
    HorizontalDivider(Modifier.padding(start = 16.dp), color = MaterialTheme.colorScheme.outlineVariant)
}

@Composable
private fun SwitchRow(title: String, checked: Boolean, onCheckedChange: (Boolean) -> Unit) {
    // The whole row is the switch, so tapping the words works and TalkBack reads its name.
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange)
            .padding(start = 16.dp, end = 12.dp, top = 6.dp, bottom = 6.dp),
    ) {
        Text(title, modifier = Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = null)
    }
}

@Composable
private fun LabeledField(
    label: String,
    value: String,
    placeholder: String,
    keyboardType: KeyboardType = KeyboardType.Text,
    onValueChange: (String) -> Unit,
) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(start = 16.dp)) {
        // Capped, so a long label (Tamil, large text) can't squeeze the field out of the row.
        Text(label, modifier = Modifier.widthIn(max = 140.dp))
        PlainField(
            value = value,
            onValueChange = onValueChange,
            placeholder = placeholder,
            keyboardType = keyboardType,
            alignEnd = true,
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
private fun PlainField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier.fillMaxWidth(),
    keyboardType: KeyboardType = KeyboardType.Text,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    singleLine: Boolean = true,
    monospace: Boolean = false,
    alignEnd: Boolean = false,
    trailing: (@Composable () -> Unit)? = null,
) {
    val style = MaterialTheme.typography.bodyLarge.let {
        var s = it
        if (monospace) s = s.copy(fontFamily = FontFamily.Monospace)
        if (alignEnd) s = s.copy(textAlign = androidx.compose.ui.text.style.TextAlign.End)
        s
    }
    TextField(
        value = value,
        onValueChange = onValueChange,
        placeholder = {
            Text(
                placeholder,
                style = style,
                modifier = if (alignEnd) Modifier.fillMaxWidth() else Modifier,
            )
        },
        textStyle = style,
        singleLine = singleLine,
        minLines = if (singleLine) 1 else 2,
        keyboardOptions = KeyboardOptions(keyboardType = keyboardType, autoCorrectEnabled = false),
        visualTransformation = visualTransformation,
        trailingIcon = trailing,
        colors = TextFieldDefaults.colors(
            focusedContainerColor = Color.Transparent,
            unfocusedContainerColor = Color.Transparent,
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
        ),
        modifier = modifier,
    )
}

/** A row of colour dots; the chosen one has a ring and a tick. */
@Composable
private fun AccentRow(selected: Accent, onChange: (Accent) -> Unit) {
    val dark = MaterialTheme.colorScheme.background.luminance() < 0.5f
    Row(Modifier.fillMaxWidth().padding(top = 12.dp)) {
        Accent.entries.forEach { option ->
            val color = if (dark) option.dark else option.light
            val isSelected = option == selected
            val name = stringResource(option.title)
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .weight(1f)
                    .height(48.dp)
                    .selectable(selected = isSelected, role = Role.RadioButton) { onChange(option) }
                    .semantics { contentDescription = name },
            ) {
                if (isSelected) {
                    Box(Modifier.size(40.dp).border(2.5.dp, color, CircleShape))
                }
                Box(Modifier.size(30.dp).clip(CircleShape).background(color))
                if (isSelected) {
                    Icon(Icons.Rounded.Check, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                }
            }
        }
    }
}
