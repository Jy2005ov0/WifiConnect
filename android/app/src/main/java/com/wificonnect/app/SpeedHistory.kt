package com.wificonnect.app

import android.content.Context
import android.text.format.DateUtils
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** One finished speed test, and where you were. */
data class SpeedRecord(
    val id: String = UUID.randomUUID().toString(),
    val time: Long,
    val download: Double,
    val upload: Double,
    val ping: Double,
    val place: String? = null,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("time", time); put("download", download); put("upload", upload); put("ping", ping)
        place?.let { put("place", it) }
    }

    companion object {
        fun fromJson(json: JSONObject): SpeedRecord? = runCatching {
            SpeedRecord(
                id = json.getString("id"),
                time = json.getLong("time"),
                download = json.getDouble("download"),
                upload = json.getDouble("upload"),
                ping = json.getDouble("ping"),
                place = json.optString("place").ifEmpty { null },
            )
        }.getOrNull()
    }
}

/** The last 200 speed tests, newest first. */
object SpeedHistory {
    private const val LIMIT = 200

    private fun prefs(context: Context) = context.getSharedPreferences("speed-history", Context.MODE_PRIVATE)

    fun load(context: Context): List<SpeedRecord> {
        val raw = prefs(context).getString("records", null) ?: return emptyList()
        return runCatching {
            val array = JSONArray(raw)
            List(array.length()) { SpeedRecord.fromJson(array.getJSONObject(it)) }.filterNotNull()
        }.getOrDefault(emptyList())
    }

    fun save(context: Context, records: List<SpeedRecord>) {
        val array = JSONArray()
        records.take(LIMIT).forEach { array.put(it.toJson()) }
        prefs(context).edit { putString("records", array.toString()) }
    }

    @Synchronized
    fun add(context: Context, record: SpeedRecord) = save(context, listOf(record) + load(context))

    @Synchronized
    fun setPlace(context: Context, id: String, place: String?) =
        save(context, load(context).map { if (it.id == id) it.copy(place = place) else it })

    /** Places you've used, most recent first, then a few common ones. */
    fun places(context: Context): List<String> {
        val suggested = listOf(R.string.place_library, R.string.place_lecture_hall, R.string.place_cafeteria, R.string.place_hostel)
            .map(context::getString)
        return (load(context).mapNotNull { it.place } + suggested).distinctBy { it.lowercase() }
    }

    data class Spot(val place: String, val download: Double, val upload: Double, val tests: Int)

    /** Average speeds per place, fastest download first. */
    fun bestSpots(records: List<SpeedRecord>): List<Spot> =
        records.filter { it.place != null }.groupBy { it.place!! }
            .map { (place, tests) -> Spot(place, tests.map { it.download }.average(), tests.map { it.upload }.average(), tests.size) }
            .sortedByDescending { it.download }

    /** Sample tests for the README screenshots. */
    fun seedDemo(context: Context) {
        val now = System.currentTimeMillis()
        val hour = 3_600_000L
        save(context, listOf(
            SpeedRecord(time = now - hour / 10, download = 92.0, upload = 42.0, ping = 18.0, place = "Library"),
            SpeedRecord(time = now - 3 * hour, download = 38.0, upload = 21.0, ping = 31.0, place = "Cafeteria"),
            SpeedRecord(time = now - 26 * hour, download = 104.0, upload = 48.0, ping = 16.0, place = "Library"),
            SpeedRecord(time = now - 50 * hour, download = 61.0, upload = 30.0, ping = 22.0, place = "Lecture Hall"),
            SpeedRecord(time = now - 75 * hour, download = 24.0, upload = 12.0, ping = 45.0, place = "Hostel"),
            SpeedRecord(time = now - 100 * hour, download = 44.0, upload = 19.0, ping = 29.0, place = "Cafeteria"),
        ))
    }
}

/** Asks where you are after a test, so the history can show the fastest places on campus. */
@Composable
fun PlacePicker(recordId: String) {
    val context = LocalContext.current
    var places by remember { mutableStateOf(SpeedHistory.places(context)) }
    var chosen by remember(recordId) { mutableStateOf<String?>(null) }
    var adding by remember { mutableStateOf(false) }
    var newPlace by remember { mutableStateOf("") }

    fun choose(place: String?) {
        chosen = place
        SpeedHistory.setPlace(context, recordId, place)
    }

    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surfaceContainer,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Place, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text(stringResource(R.string.place_where), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            }
            Spacer(Modifier.height(10.dp))
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                places.forEach { place ->
                    PlaceChip(place, selected = chosen == place) { choose(if (chosen == place) null else place) }
                }
                PlaceChip("+ " + stringResource(R.string.place_other), selected = false) {
                    newPlace = ""
                    adding = true
                }
            }
        }
    }

    if (adding) {
        AlertDialog(
            onDismissRequest = { adding = false },
            title = { Text(stringResource(R.string.place_name_title)) },
            text = {
                OutlinedTextField(
                    value = newPlace,
                    onValueChange = { newPlace = it },
                    placeholder = { Text(stringResource(R.string.place_hint)) },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    val place = newPlace.trim()
                    if (place.isNotEmpty()) {
                        if (place !in places) places = listOf(place) + places
                        choose(place)
                    }
                    adding = false
                }) { Text(stringResource(R.string.save)) }
            },
            dismissButton = { TextButton(onClick = { adding = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun PlaceChip(title: String, selected: Boolean, onClick: () -> Unit) {
    Text(
        title,
        style = MaterialTheme.typography.labelLarge,
        color = if (selected) Color.White else MaterialTheme.colorScheme.onSurface,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f))
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { this.selected = selected }
            .padding(horizontal = 14.dp, vertical = 9.dp),
    )
}

/** Past speed tests, with the fastest places on campus. */
@Composable
fun SpeedHistoryScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    var records by remember { mutableStateOf(SpeedHistory.load(context)) }
    var confirmClear by remember { mutableStateOf(false) }
    val spots = SpeedHistory.bestSpots(records).take(6)

    SimplePage(
        stringResource(R.string.speed_history_title),
        onBack,
        actions = {
            if (records.isNotEmpty()) TextButton(onClick = { confirmClear = true }) { Text(stringResource(R.string.history_clear)) }
        },
    ) {
        if (spots.isNotEmpty()) {
            Section(header = stringResource(R.string.spots_title), footer = stringResource(R.string.spots_footer)) {
                val fastest = spots.maxOf { it.download }.coerceAtLeast(1.0)
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    spots.forEach { spot ->
                        Column {
                            Row {
                                Text(spot.place, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                                Text(
                                    "${SpeedTestViewModel.format(spot.download)} Mbps",
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            Spacer(Modifier.height(5.dp))
                            Box(
                                Modifier
                                    .fillMaxWidth((spot.download / fastest).toFloat().coerceIn(0.04f, 1f))
                                    .height(10.dp)
                                    .clip(RoundedCornerShape(5.dp))
                                    .background(MaterialTheme.colorScheme.primary),
                            )
                        }
                    }
                }
            }
        }

        Section(header = stringResource(R.string.speed_recent), footer = null) {
            if (records.isEmpty()) {
                Text(
                    stringResource(R.string.speed_history_empty),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(16.dp),
                )
            }
            records.forEachIndexed { index, record ->
                if (index > 0) Divider()
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
                    Row {
                        Text(
                            record.place ?: stringResource(R.string.place_unnamed),
                            fontWeight = FontWeight.SemiBold,
                            color = if (record.place == null) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            DateUtils.getRelativeTimeSpanString(record.time, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS).toString(),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Text(
                        "↓ ${SpeedTestViewModel.format(record.download)} · ↑ ${SpeedTestViewModel.format(record.upload)} Mbps · ${record.ping.toInt()} ms",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }

    if (confirmClear) {
        AlertDialog(
            onDismissRequest = { confirmClear = false },
            title = { Text(stringResource(R.string.speed_clear_confirm)) },
            confirmButton = {
                TextButton(onClick = {
                    records = emptyList()
                    SpeedHistory.save(context, emptyList())
                    confirmClear = false
                }) { Text(stringResource(R.string.history_clear), color = Color(0xFFFF3B30)) }
            },
            dismissButton = { TextButton(onClick = { confirmClear = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}
