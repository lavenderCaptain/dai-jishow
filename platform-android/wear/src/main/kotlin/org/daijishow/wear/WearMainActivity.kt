package org.daijishow.wear

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.material.*
import org.daijishow.core.*
import kotlin.math.roundToInt

class WearMainActivity : ComponentActivity() {
    private var engine: DaiJishowEngine? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val dbFile = CorpusLocator.resolveOrExtractDatabase(this)
        engine = dbFile?.let { DaiJishowEngine.open(it.absolutePath) }
        val pushDir = CorpusLocator.preferredPushDirectory(this)

        setContent {
            MaterialTheme {
                DaiJishowWearApp(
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

private enum class WearScreen { RADIAL, LIST }

@Composable
private fun DaiJishowWearApp(
    engine: DaiJishowEngine?,
    expectedDbPath: String,
) {
    if (engine == null) {
        Scaffold(timeText = { TimeText() }) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black)
                    .padding(18.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = "daijishow.db Missing",
                    style = MaterialTheme.typography.title3,
                    textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    text = "Push via adb to:\n$expectedDbPath",
                    style = MaterialTheme.typography.caption3,
                    color = MaterialTheme.colors.primary,
                    textAlign = TextAlign.Center,
                )
            }
        }
        return
    }

    var centerCp by remember { mutableIntStateOf(0x5927) } // 大
    var screen by remember { mutableStateOf(WearScreen.RADIAL) }
    val fisheye = remember(centerCp) {
        engine.solveFisheye(
            centerCodepoint = centerCp,
            mode = FisheyeMode.COMPOUNDS,
            aspectRatio = 1f,
            maxPerSide = 4,
        )
    }
    val nodes = remember(fisheye) { fisheye.nodes.filter { !it.isOverflowPreview } }
    val centerGlyph = remember(centerCp) { String(Character.toChars(centerCp)) }

    Scaffold(
        timeText = {
            if (screen == WearScreen.LIST) TimeText()
        },
    ) {
        when (screen) {
            WearScreen.RADIAL -> {
                BoxWithConstraints(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(Color.Black),
                ) {
                    val widthPx = constraints.maxWidth.toFloat()
                    val heightPx = constraints.maxHeight.toFloat()
                    val cx = widthPx * 0.5f
                    val cy = heightPx * 0.5f

                    Canvas(modifier = Modifier.fillMaxSize()) {
                        nodes.forEach { node ->
                            val nx = cx + node.normX * (widthPx * 0.38f)
                            val ny = cy + node.normY * (heightPx * 0.38f)
                            drawLine(
                                color = wearTierColor(node.commonalityTier).copy(alpha = 0.35f),
                                start = Offset(cx, cy),
                                end = Offset(nx, ny),
                                strokeWidth = 2f,
                            )
                        }
                    }

                    nodes.forEach { node ->
                        val nx = cx + node.normX * (widthPx * 0.38f)
                        val ny = cy + node.normY * (heightPx * 0.38f)
                        val sizeDp = 34.dp
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .offset {
                                    val half = sizeDp.toPx() * 0.5f
                                    IntOffset((nx - half).roundToInt(), (ny - half).roundToInt())
                                }
                                .size(sizeDp)
                                .clip(CircleShape)
                                .background(wearTierColor(node.commonalityTier).copy(alpha = 0.22f))
                                .border(1.dp, wearTierColor(node.commonalityTier), CircleShape)
                                .clickable { centerCp = node.codepoint },
                        ) {
                            Text(node.glyph, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                        }
                    }

                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .align(Alignment.Center)
                            .size(56.dp)
                            .clip(CircleShape)
                            .background(MaterialTheme.colors.primary.copy(alpha = 0.25f))
                            .border(2.dp, MaterialTheme.colors.primary, CircleShape)
                            .clickable { screen = WearScreen.LIST },
                    ) {
                        Text(centerGlyph, fontSize = 24.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }

            WearScreen.LIST -> {
                ScalingLazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(Color.Black),
                ) {
                    item {
                        CompactChip(
                            onClick = { screen = WearScreen.RADIAL },
                            label = { Text("Fisheye: $centerGlyph") },
                        )
                    }
                    items(nodes, key = { it.codepoint }) { node ->
                        TitleCard(
                            onClick = {
                                centerCp = node.codepoint
                                screen = WearScreen.RADIAL
                            },
                            title = {
                                Text(
                                    text = "${node.compoundWord.ifEmpty { node.glyph }} (${node.compoundKana})",
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            },
                        ) {
                            Text(
                                text = node.compoundGloss.ifEmpty { node.tierLabel },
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

private fun wearTierColor(tier: Int): Color = when (tier) {
    0 -> Color(0xFF38BDF8)
    1 -> Color(0xFF34D399)
    2 -> Color(0xFFFBBF24)
    else -> Color(0xFFA78BFA)
}
