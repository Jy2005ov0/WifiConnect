package com.wificonnect.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import java.text.DateFormat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

/** The numbers behind the Stats page. */
private class Stats(entries: List<HistoryEntry>, now: Long = System.currentTimeMillis()) {
    val signIns: Int
    val successRate: Double?
    val averageSeconds: Double?
    val automaticShare: Double?
    /** The last 8 weeks, oldest first: when each starts, and its sign-ins. */
    val weeks: List<Pair<Long, Int>>
    val hours: List<Int>

    init {
        val signedIn = entries.filter { it.result == HistoryEntry.Result.SIGNED_IN }
        val attempts = entries.filter { it.result != HistoryEntry.Result.SIGNED_OUT }
        val successes = attempts.filter { it.result != HistoryEntry.Result.FAILED }
        signIns = signedIn.size
        successRate = if (attempts.isEmpty()) null else successes.size.toDouble() / attempts.size
        averageSeconds = if (signedIn.isEmpty()) null else signedIn.map { it.durationMs }.average() / 1000
        automaticShare = if (signedIn.isEmpty()) null else signedIn.count { it.trigger != SignInTrigger.APP }.toDouble() / signedIn.size

        val calendar = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.DAY_OF_WEEK, firstDayOfWeek)
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }
        val thisWeek = calendar.timeInMillis
        val week = 7 * 24 * 3_600_000L
        weeks = (7 downTo 0).map { back ->
            val start = thisWeek - back * week
            start to signedIn.count { it.time >= start && it.time < start + week }
        }
        val byHour = IntArray(24)
        successes.forEach {
            byHour[Calendar.getInstance().apply { timeInMillis = it.time }.get(Calendar.HOUR_OF_DAY)]++
        }
        hours = byHour.toList()
    }
}

/** Numbers and charts from your sign-in history. */
@Composable
fun StatsScreen(onBack: () -> Unit, showBack: Boolean = true, title: String? = null) {
    val context = LocalContext.current
    val entries = remember { History.load(context) }
    val stats = remember(entries) { Stats(entries) }
    fun percent(value: Double?) = value?.let { "${(it * 100).roundToInt()}%" } ?: "–"

    SimplePage(title ?: stringResource(R.string.stats_title), onBack, showBack = showBack) {
        Spacer(Modifier.height(8.dp))
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatsTile(Icons.Rounded.CheckCircle, Green, stats.signIns.toString(), stringResource(R.string.stats_total), Modifier.weight(1f))
            StatsTile(Icons.Rounded.Percent, Blue, percent(stats.successRate), stringResource(R.string.stats_success), Modifier.weight(1f))
        }
        Spacer(Modifier.height(12.dp))
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StatsTile(
                Icons.Rounded.Bolt, Orange,
                stats.averageSeconds?.let { String.format(Locale.getDefault(), "%.1f s", it) } ?: "–",
                stringResource(R.string.stats_avg_time), Modifier.weight(1f),
            )
            StatsTile(Icons.Rounded.AutoAwesome, Color(0xFFAF52DE), percent(stats.automaticShare), stringResource(R.string.stats_automatic), Modifier.weight(1f))
        }

        val dayMonth = remember { SimpleDateFormat(android.text.format.DateFormat.getBestDateTimePattern(Locale.getDefault(), "dMMM"), Locale.getDefault()) }
        ChartCard(stringResource(R.string.stats_weeks)) {
            Bars(
                values = stats.weeks.map { it.second },
                color = MaterialTheme.colorScheme.primary,
                height = 150,
                labels = stats.weeks.mapIndexed { i, (start, _) -> if (i % 2 == 0) dayMonth.format(Date(start)) else "" },
                showValues = true,
            )
        }
        val hourFormat = remember { DateFormat.getTimeInstance(DateFormat.SHORT) }
        ChartCard(stringResource(R.string.stats_hours)) {
            Bars(
                values = stats.hours,
                color = Orange,
                height = 120,
                labels = (0..23).map { hour ->
                    if (hour % 6 == 0) {
                        val time = Calendar.getInstance().apply { set(Calendar.HOUR_OF_DAY, hour); set(Calendar.MINUTE, 0) }.time
                        hourFormat.format(time)
                    } else ""
                },
                spacing = 2,
            )
        }

        Text(
            stringResource(R.string.stats_footer, entries.size),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 16.dp),
        )
    }
}

@Composable
private fun StatsTile(icon: ImageVector, color: Color, value: String, label: String, modifier: Modifier) {
    Surface(shape = RoundedCornerShape(22.dp), color = MaterialTheme.colorScheme.surfaceContainer, modifier = modifier.fillMaxHeight()) {
        Column(Modifier.padding(14.dp).semantics(mergeDescendants = true) {}) {
            Icon(icon, contentDescription = null, tint = color, modifier = Modifier.size(20.dp))
            Spacer(Modifier.height(8.dp))
            Text(value, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.02).em, maxLines = 1)
            Text(label, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun ChartCard(title: String, content: @Composable ColumnScope.() -> Unit) {
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surfaceContainer,
        modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
    ) {
        Column(Modifier.padding(16.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(12.dp))
            content()
        }
    }
}

/** A simple bar chart: bars grow from the bottom, with labels underneath. */
@Composable
private fun Bars(values: List<Int>, color: Color, height: Int, labels: List<String>, spacing: Int = 8, showValues: Boolean = false) {
    val highest = (values.maxOrNull() ?: 0).coerceAtLeast(1)
    Row(
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.spacedBy(spacing.dp),
        modifier = Modifier.fillMaxWidth().height(height.dp),
    ) {
        values.forEach { value ->
            Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.Bottom, horizontalAlignment = Alignment.CenterHorizontally) {
                if (showValues && value > 0) {
                    Text(value.toString(), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Box(
                    Modifier
                        .fillMaxWidth()
                        .fillMaxHeight((value.toFloat() / highest * 0.85f).coerceAtLeast(0.02f))
                        .clip(RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp))
                        .background(if (value == 0) color.copy(alpha = 0.18f) else color),
                )
            }
        }
    }
    Spacer(Modifier.height(6.dp))
    Row(Modifier.fillMaxWidth()) {
        labels.forEach { label ->
            Text(
                label,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Visible,
                modifier = Modifier.weight(1f),
            )
        }
    }
}
