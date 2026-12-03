package org.daijishow.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Hub
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.daijishow.core.*
import kotlin.math.roundToInt

class MainActivity : ComponentActivity() {
    private var engine: DaiJishowEngine? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val dbFile = CorpusLocator.resolveOrExtractDatabase(this)
        engine = dbFile?.let { DaiJishowEngine.open(it.absolutePath) }
        val pushDir = CorpusLocator.preferredPushDirectory(this)

        setContent {
            val colors = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()
            MaterialTheme(colorScheme = colors) {
                DaiJishowAndroidApp(
                    engine = engine,
                    expectedDbPath = "$pushDir/daijishow.db",
                )
            }
        }
    }

    override fun onDestroy() {
        engine?.close()
        engine = null
        super.onDestroy()
    }
}

private enum class AndroidTab { SEARCH, FISHEYE }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DaiJishowAndroidApp(
    engine: DaiJishowEngine?,
    expectedDbPath: String,
) {
    var activeTab by remember { mutableStateOf(AndroidTab.SEARCH) }
    var query by remember { mutableStateOf("") }
    var searchResults by remember { mutableStateOf<List<WordHit>>(emptyList()) }
    var selectedEntry by remember { mutableStateOf<EntryDetail?>(null) }
    var centerKanjiCp by remember { mutableIntStateOf(0x5927) } // 大
    var fisheyeMode by remember { mutableStateOf(FisheyeMode.COMPOUNDS) }
    var selectedFisheyeNode by remember { mutableStateOf<FisheyeNode?>(null) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Dai-Jishow") },
                actions = {
                    if (engine != null) {
                        FilterChip(
                            selected = activeTab == AndroidTab.SEARCH,
                            onClick = { activeTab = AndroidTab.SEARCH },
                            label = { Text("Search") },
                            leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
                        )
                        Spacer(Modifier.width(6.dp))
                        FilterChip(
                            selected = activeTab == AndroidTab.FISHEYE,
                            onClick = { activeTab = AndroidTab.FISHEYE },
                            label = { Text("Fisheye") },
                            leadingIcon = { Icon(Icons.Default.Hub, contentDescription = null) },
                        )
                        Spacer(Modifier.width(8.dp))
                    }
                },
            )
        },
    ) { padding ->
        if (engine == null) {
            DatabaseSetupCard(
                expectedDbPath = expectedDbPath,
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding)
                    .padding(20.dp),
            )
            return@Scaffold
        }

        when (activeTab) {
            AndroidTab.SEARCH -> {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding)
                        .padding(horizontal = 16.dp),
                ) {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { next ->
                            query = next
                            selectedEntry = null
                            searchResults = engine.searchWords(next, limit = 50)
                        },
                        placeholder = { Text("Search Kanji, Kana, Romaji, English…") },
                        leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
                        trailingIcon = {
                            if (query.isNotEmpty()) {
                                IconButton(onClick = {
                                    query = ""
                                    searchResults = emptyList()
                                    selectedEntry = null
                                }) {
                                    Icon(Icons.Default.Close, contentDescription = "Clear")
                                }
                            }
                        },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Spacer(Modifier.height(10.dp))

                    val entry = selectedEntry
                    if (entry != null) {
                        EntryDetailPane(
                            detail = entry,
                            onBack = { selectedEntry = null },
                            onOpenFisheye = { cp ->
                                centerKanjiCp = cp
                                activeTab = AndroidTab.FISHEYE
                            },
                        )
                    } else {
                        LazyColumn(
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(searchResults, key = { it.entryId }) { hit ->
                                ElevatedCard(
                                    onClick = { selectedEntry = engine.getEntryDetail(hit.entryId) },
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Column(Modifier.padding(14.dp)) {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            Text(
                                                text = hit.displayHead,
                                                style = MaterialTheme.typography.titleMedium,
                                                fontWeight = FontWeight.Bold,
                                            )
                                            if (hit.kanjiHead.isNotEmpty() && hit.kanaHead.isNotEmpty()) {
                                                Spacer(Modifier.width(8.dp))
                                                Text(
                                                    text = hit.kanaHead,
                                                    style = MaterialTheme.typography.bodyMedium,
                                                    color = MaterialTheme.colorScheme.primary,
                                                )
                                            }
                                        }
                                        if (hit.primaryGloss.isNotEmpty()) {
                                            Spacer(Modifier.height(4.dp))
                                            Text(
                                                text = hit.primaryGloss,
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                maxLines = 2,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            AndroidTab.FISHEYE -> {
                val fisheye = remember(centerKanjiCp, fisheyeMode) {
                    engine.solveFisheye(centerCodepoint = centerKanjiCp, mode = fisheyeMode, maxPerSide = 8)
                }
                val visibleNodes = remember(fisheye) { fisheye.nodes.filter { !it.isOverflowPreview } }
                val centerGlyph = remember(centerKanjiCp) { String(Character.toChars(centerKanjiCp)) }

                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding)
                        .padding(12.dp),
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FisheyeMode.entries.forEach { mode ->
                            FilterChip(
                                selected = fisheyeMode == mode,
                                onClick = {
                                    fisheyeMode = mode
                                    selectedFisheyeNode = null
                                },
                                label = { Text(mode.label) },
                            )
                        }
                    }
                    Spacer(Modifier.height(8.dp))

                    BoxWithConstraints(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(20.dp))
                            .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f)),
                    ) {
                        val widthPx = constraints.maxWidth.toFloat()
                        val heightPx = constraints.maxHeight.toFloat()
                        val cx = widthPx * 0.5f
                        val cy = heightPx * 0.5f

                        Canvas(modifier = Modifier.fillMaxSize()) {
                            visibleNodes.forEach { node ->
                                val nx = cx + node.normX * (widthPx * 0.44f)
                                val ny = cy + node.normY * (heightPx * 0.42f)
                                drawLine(
                                    color = tierColor(node.commonalityTier).copy(alpha = 0.28f),
                                    start = Offset(cx, cy),
                                    end = Offset(nx, ny),
                                    strokeWidth = 2f,
                                )
                            }
                        }

                        visibleNodes.forEach { node ->
                            val nx = cx + node.normX * (widthPx * 0.44f)
                            val ny = cy + node.normY * (heightPx * 0.42f)
                            val sizeDp = (44f * node.scale.coerceIn(0.75f, 1.35f)).dp
                            val isSel = selectedFisheyeNode?.codepoint == node.codepoint
                            Box(
                                contentAlignment = Alignment.Center,
                                modifier = Modifier
                                    .offset {
                                        val px = (sizeDp.toPx() * 0.5f)
                                        IntOffset((nx - px).roundToInt(), (ny - px).roundToInt())
                                    }
                                    .size(sizeDp)
                                    .clip(CircleShape)
                                    .background(tierColor(node.commonalityTier).copy(alpha = if (isSel) 0.32f else 0.14f))
                                    .border(
                                        width = if (isSel) 2.dp else 1.dp,
                                        color = tierColor(node.commonalityTier),
                                        shape = CircleShape,
                                    )
                                    .clickable {
                                        if (isSel) {
                                            centerKanjiCp = node.codepoint
                                            selectedFisheyeNode = null
                                        } else {
                                            selectedFisheyeNode = node
                                        }
                                    },
                            ) {
                                Text(node.glyph, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                            }
                        }

                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .align(Alignment.Center)
                                .size(78.dp)
                                .clip(CircleShape)
                                .background(MaterialTheme.colorScheme.primaryContainer)
                                .border(2.dp, MaterialTheme.colorScheme.primary, CircleShape),
                        ) {
                            Text(centerGlyph, fontSize = 34.sp, fontWeight = FontWeight.Bold)
                        }
                    }

                    selectedFisheyeNode?.let { active ->
                        Spacer(Modifier.height(8.dp))
                        ElevatedCard(modifier = Modifier.fillMaxWidth()) {
                            Row(
                                modifier = Modifier.padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = "${active.compoundWord.ifEmpty { active.glyph }} (${active.compoundKana})",
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.Bold,
                                    )
                                    Text(
                                        text = active.compoundGloss.ifEmpty { active.tierLabel },
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                                TextButton(onClick = {
                                    centerKanjiCp = active.codepoint
                                    selectedFisheyeNode = null
                                }) {
                                    Text("Re-center")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun EntryDetailPane(
    detail: EntryDetail,
    onBack: () -> Unit,
    onOpenFisheye: (Int) -> Unit,
) {
    LazyColumn(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxSize()) {
        item {
            TextButton(onClick = onBack) { Text("← Back to results") }
            Text(detail.header.displayHead, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            if (detail.header.kanaHead.isNotEmpty()) {
                Text(detail.header.kanaHead, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
            }
            val kanjiCells = detail.rubyCells.filter { it.kanjiCodepoint != 0 }
            if (kanjiCells.isNotEmpty()) {
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    kanjiCells.forEach { cell ->
                        AssistChip(
                            onClick = { onOpenFisheye(cell.kanjiCodepoint) },
                            label = { Text("${cell.surface} in Fisheye") },
                        )
                    }
                }
            }
        }
        items(detail.senses.toList()) { sense ->
            ElevatedCard(modifier = Modifier.fillMaxWidth()) {
                Column(Modifier.padding(12.dp)) {
                    Text("${sense.senseIndex + 1}. ${sense.englishGlosses}", style = MaterialTheme.typography.bodyMedium)
                }
            }
        }
    }
}

@Composable
private fun DatabaseSetupCard(expectedDbPath: String, modifier: Modifier = Modifier) {
    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        ElevatedCard(modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("daijishow.db Not Found", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text(
                    "The C++ engine & JNI bridge are loaded, but the offline corpus database hasn't been copied to the device yet.",
                    style = MaterialTheme.typography.bodyMedium,
                )
                Text(
                    "Push from the repo root via adb:\nadb push build/daijishow.db \"$expectedDbPath\"",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.primary,
                )
            }
        }
    }
}

private fun tierColor(tier: Int): Color = when (tier) {
    0 -> Color(0xFF38BDF8) // Core
    1 -> Color(0xFF34D399) // Joyo
    2 -> Color(0xFFFBBF24) // Literary
    else -> Color(0xFFA78BFA) // Kyujitai
}
