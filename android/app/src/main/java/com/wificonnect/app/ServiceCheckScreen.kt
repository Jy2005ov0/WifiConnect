package com.wificonnect.app

import android.content.Context
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material.icons.automirrored.rounded.Chat
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.HttpURLConnection
import java.net.URL

/** "Is it just me?": whether the sites students use most can be reached over the Wi-Fi. */
object ServiceCheck {
    class Service(
        val id: String,
        val name: String,
        val url: String,
        val icon: ImageVector,
        val color: Color,
        /** Where the site may send you and still count as working (e.g. Teams goes to Microsoft's sign-in). */
        val domains: List<String>,
    )

    sealed interface Result {
        data object Checking : Result
        data class Ok(val milliseconds: Long) : Result
        /** Sent to a different page instead: usually the Wi-Fi's login page. */
        data object LoginPage : Result
        data object Failed : Result
    }

    val services = listOf(
        Service("google", "Google", "https://www.google.com/generate_204", Icons.Rounded.Search, Color(0xFF007AFF), listOf("google.com")),
        Service("youtube", "YouTube", "https://www.youtube.com/", Icons.Rounded.PlayArrow, Color(0xFFFF3B30), listOf("youtube.com", "google.com")),
        Service("whatsapp", "WhatsApp", "https://web.whatsapp.com/", Icons.AutoMirrored.Rounded.Chat, Color(0xFF34C759), listOf("whatsapp.com", "whatsapp.net")),
        Service("instagram", "Instagram", "https://www.instagram.com/", Icons.Rounded.PhotoCamera, Color(0xFFFF2D55), listOf("instagram.com")),
        Service(
            "teams", "Microsoft Teams", "https://teams.microsoft.com/", Icons.Rounded.Groups, Color(0xFF5856D6),
            listOf("microsoft.com", "microsoftonline.com", "live.com", "office.com", "cloud.microsoft"),
        ),
        Service("utar", "UTAR Website", "https://www.utar.edu.my/", Icons.Rounded.AccountBalance, Color(0xFFFF9500), listOf("utar.edu.my")),
        Service("portal", "UTAR Portal", "https://portal.utar.edu.my/", Icons.Rounded.School, Color(0xFF30B0C7), listOf("utar.edu.my")),
    )

    /** Finished results for the README screenshots. */
    fun demoResults(): Map<String, Result> =
        services.zip(listOf(38L, 64L, 52L, 71L, 95L, 120L, 140L))
            .associate<Pair<Service, Long>, String, Result> { (s, ms) -> s.id to Result.Ok(ms) } +
            ("portal" to Result.Failed)

    suspend fun check(context: Context, service: Service): Result = withContext(Dispatchers.IO) {
        // The Wi-Fi only: that's what's being checked.
        val wifi = PortalLogin.wifiNetwork(context) ?: return@withContext Result.Failed
        val start = System.nanoTime()
        try {
            val conn = (wifi.openConnection(URL(service.url)) as HttpURLConnection).apply {
                connectTimeout = 8_000
                readTimeout = 8_000
                useCaches = false
                instanceFollowRedirects = true
            }
            try {
                conn.responseCode
                val ms = (System.nanoTime() - start) / 1_000_000
                val host = conn.url.host.lowercase()
                if (service.domains.any { host == it || host.endsWith(".$it") }) Result.Ok(ms) else Result.LoginPage
            } finally {
                conn.disconnect()
            }
        } catch (e: Exception) {
            Result.Failed
        }
    }
}

@Composable
fun ServiceCheckScreen(onBack: () -> Unit, demo: Boolean = false) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val results = remember { mutableStateMapOf<String, ServiceCheck.Result>() }
    var running by remember { mutableStateOf(false) }

    fun run() {
        if (running) return
        running = true
        ServiceCheck.services.forEach { results[it.id] = ServiceCheck.Result.Checking }
        scope.launch {
            ServiceCheck.services.map { service ->
                async { results[service.id] = ServiceCheck.check(context, service) }
            }.awaitAll()
            running = false
        }
    }
    LaunchedEffect(Unit) { if (demo) results.putAll(ServiceCheck.demoResults()) else run() }

    val total = ServiceCheck.services.size
    val working = results.values.count { it is ServiceCheck.Result.Ok }
    val busy = running || results.isEmpty()
    val (icon, color) = when {
        busy -> Icons.Rounded.Sensors to MaterialTheme.colorScheme.primary
        working == total -> Icons.Rounded.Verified to Green
        working == 0 -> Icons.Rounded.WifiOff to Color(0xFFFF3B30)
        else -> Icons.Rounded.Warning to Orange
    }

    SimplePage(stringResource(R.string.svc_title), onBack) {
        Spacer(Modifier.height(8.dp))
        AnimatedContent(icon, label = "summary") {
            Icon(it, contentDescription = null, tint = color, modifier = Modifier.size(48.dp))
        }
        Spacer(Modifier.height(8.dp))
        Text(
            when {
                busy -> stringResource(R.string.svc_checking)
                working == total -> stringResource(R.string.svc_all_ok)
                working == 0 -> stringResource(R.string.svc_none_ok)
                else -> stringResource(R.string.svc_some_work, working, total)
            },
            style = MaterialTheme.typography.headlineSmall,
            fontWeight = FontWeight.ExtraBold,
            textAlign = TextAlign.Center,
        )
        Text(
            stringResource(
                when {
                    busy -> R.string.svc_checking_detail
                    working == total -> R.string.svc_all_ok_detail
                    working == 0 -> R.string.svc_none_ok_detail
                    else -> R.string.svc_some_detail
                }
            ),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 4.dp, start = 16.dp, end = 16.dp),
        )

        Section(header = "", footer = stringResource(R.string.svc_footer)) {
            ServiceCheck.services.forEachIndexed { index, service ->
                if (index > 0) Divider()
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .padding(horizontal = 14.dp)
                        .semantics(mergeDescendants = true) {},
                ) {
                    IconBadge(service.icon, service.color)
                    Spacer(Modifier.width(14.dp))
                    Text(service.name, modifier = Modifier.weight(1f))
                    ServiceStatus(results[service.id])
                }
            }
        }

        Spacer(Modifier.height(20.dp))
        FilledTonalButton(
            onClick = ::run,
            enabled = !running,
            modifier = Modifier.fillMaxWidth().heightIn(min = 50.dp),
        ) { Text(stringResource(R.string.svc_again), fontWeight = FontWeight.SemiBold) }
    }
}

@Composable
private fun ServiceStatus(result: ServiceCheck.Result?) {
    when (result) {
        is ServiceCheck.Result.Ok -> Dot(Green, stringResource(R.string.svc_ms, result.milliseconds.toInt()), MaterialTheme.colorScheme.onSurfaceVariant)
        ServiceCheck.Result.LoginPage -> Dot(Orange, stringResource(R.string.svc_login_page), Orange)
        ServiceCheck.Result.Failed -> Dot(Color(0xFFFF3B30), stringResource(R.string.svc_failed), Color(0xFFFF3B30))
        else -> CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
    }
}

@Composable
private fun Dot(color: Color, text: String, textColor: Color) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(9.dp).clip(CircleShape).background(color))
        Spacer(Modifier.width(6.dp))
        Text(text, style = MaterialTheme.typography.bodyMedium, color = textColor)
    }
}

/** A white icon on a small coloured rounded square, like the iPhone's Settings rows. */
@Composable
fun IconBadge(icon: ImageVector, color: Color, size: Int = 30) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(size.dp)
            .clip(RoundedCornerShape((size * 0.3f).dp))
            .background(Brush.verticalGradient(listOf(lerp(color, Color.White, 0.18f), color))),
    ) {
        Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size((size * 0.6f).dp))
    }
}
