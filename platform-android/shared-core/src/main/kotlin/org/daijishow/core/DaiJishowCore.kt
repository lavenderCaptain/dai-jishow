package org.daijishow.core

import java.io.Closeable

enum class SearchMode(val value: Int) {
    AUTO(0),
    PREFIX(1),
    EXACT(2),
    ANY(3),
    HOMONYMS(4),
    ENGLISH(5),
}

enum class FisheyeMode(val value: Int, val label: String) {
    COMPOUNDS(0, "Compounds"),
    COMPONENTS(1, "Components"),
    YOJIJUKUGO(2, "Yojijukugo"),
}

data class WordHit(
    val entryId: Long,
    val kanjiHead: String,
    val kanaHead: String,
    val altForms: String,
    val primaryGloss: String,
    val posMask: Long,
    val pitchAccent: Int,
    val freqRank: Long,
    val pairEntryId: Long,
    val isName: Boolean,
) {
    val displayHead: String get() = kanjiHead.ifEmpty { kanaHead }
}

data class RubyCell(
    val surface: String,
    val furigana: String,
    val kanjiCodepoint: Int,
)

data class SenseItem(
    val senseIndex: Int,
    val posMask: Long,
    val englishGlosses: String,
    val japaneseGlosses: String,
)

data class SentenceToken(
    val utf16Offset: Int,
    val utf16Length: Int,
    val entryId: Long,
    val kanaReading: String,
)

data class ExampleSentence(
    val sentenceId: Long,
    val japaneseText: String,
    val englishText: String,
    val tokens: Array<SentenceToken>,
)

data class EntryDetail(
    val header: WordHit,
    val pairedKanji: String,
    val pairedKana: String,
    val rubyCells: Array<RubyCell>,
    val senses: Array<SenseItem>,
    val sentences: Array<ExampleSentence>,
)

data class StrokePoint(val x: Float, val y: Float)

data class StrokePolyline(val points: Array<StrokePoint>)

data class KanjiDetail(
    val codepoint: Int,
    val glyph: String,
    val strokes: Int,
    val grade: Int,
    val jlpt: Int,
    val freqRank: Long,
    val radicalId: Int,
    val skipCode: Int,
    val fourCorner: Int,
    val kyujitaiCodepoint: Int,
    val onReadings: String,
    val kunReadings: String,
    val meanings: String,
    val componentRadicals: String,
    val strokePolylines: Array<StrokePolyline>,
)

data class FisheyeNode(
    val codepoint: Int,
    val glyph: String,
    val side: Int,
    val commonalityTier: Int,
    val isOverflowPreview: Boolean,
    val topEntryId: Long,
    val compoundWord: String,
    val compoundKana: String,
    val compoundGloss: String,
    val sharePct: Float,
    val normX: Float,
    val normY: Float,
    val scale: Float,
    val opacity: Float,
) {
    val tierLabel: String
        get() = when (commonalityTier) {
            0 -> "Core"
            1 -> "Jōyō"
            2 -> "Literary"
            else -> "Kyūjitai"
        }
}

data class FisheyeResult(
    val nodes: Array<FisheyeNode>,
    val leftOverflow: Int,
    val rightOverflow: Int,
)

internal object DaiJishowNative {
    init {
        System.loadLibrary("daijishow_jni")
    }

    @JvmStatic external fun nativeCreateEngine(dbPath: String): Long
    @JvmStatic external fun nativeDestroyEngine(handle: Long)
    @JvmStatic external fun nativeSearchWords(
        handle: Long,
        query: String,
        mode: Int,
        includeNames: Boolean,
        limit: Int,
    ): Array<WordHit>
    @JvmStatic external fun nativeGetEntryDetail(handle: Long, entryId: Long): EntryDetail?
    @JvmStatic external fun nativeGetKanjiDetail(handle: Long, codepoint: Int): KanjiDetail?
    @JvmStatic external fun nativeSolveFisheye(
        handle: Long,
        centerCodepoint: Int,
        mode: Int,
        includeNames: Boolean,
        hasFocus: Boolean,
        focusX: Float,
        focusY: Float,
        aspectRatio: Float,
        maxPerSide: Int,
    ): FisheyeResult
    @JvmStatic external fun nativeSearchRadicals(
        handle: Long,
        radicalIds: IntArray,
        targetStrokes: Int,
        strokeTolerance: Int,
    ): IntArray
    @JvmStatic external fun nativePushRecentKanji(handle: Long, codepoint: Int)
    @JvmStatic external fun nativeGetRecentKanji(handle: Long): IntArray
}

class DaiJishowEngine private constructor(private var handle: Long) : Closeable {
    companion object {
        fun open(dbPath: String): DaiJishowEngine? {
            val ptr = DaiJishowNative.nativeCreateEngine(dbPath)
            return if (ptr != 0L) DaiJishowEngine(ptr) else null
        }
    }

    fun searchWords(
        query: String,
        mode: SearchMode = SearchMode.AUTO,
        includeNames: Boolean = false,
        limit: Int = 50,
    ): List<WordHit> {
        val ptr = handle
        if (ptr == 0L || query.isBlank()) return emptyList()
        return DaiJishowNative.nativeSearchWords(ptr, query, mode.value, includeNames, limit).toList()
    }

    fun getEntryDetail(entryId: Long): EntryDetail? {
        val ptr = handle
        if (ptr == 0L) return null
        return DaiJishowNative.nativeGetEntryDetail(ptr, entryId)
    }

    fun getKanjiDetail(codepoint: Int): KanjiDetail? {
        val ptr = handle
        if (ptr == 0L) return null
        return DaiJishowNative.nativeGetKanjiDetail(ptr, codepoint)
    }

    fun solveFisheye(
        centerCodepoint: Int,
        mode: FisheyeMode = FisheyeMode.COMPOUNDS,
        includeNames: Boolean = false,
        hasFocus: Boolean = false,
        focusX: Float = 0f,
        focusY: Float = 0f,
        aspectRatio: Float = 1.6f,
        maxPerSide: Int = 7,
    ): FisheyeResult {
        val ptr = handle
        if (ptr == 0L) return FisheyeResult(emptyArray(), 0, 0)
        return DaiJishowNative.nativeSolveFisheye(
            ptr,
            centerCodepoint,
            mode.value,
            includeNames,
            hasFocus,
            focusX,
            focusY,
            aspectRatio,
            maxPerSide,
        )
    }

    fun searchRadicals(
        radicalIds: IntArray,
        targetStrokes: Int = 0,
        strokeTolerance: Int = 0,
    ): IntArray {
        val ptr = handle
        if (ptr == 0L) return IntArray(0)
        return DaiJishowNative.nativeSearchRadicals(ptr, radicalIds, targetStrokes, strokeTolerance)
    }

    fun pushRecentKanji(codepoint: Int) {
        val ptr = handle
        if (ptr != 0L) DaiJishowNative.nativePushRecentKanji(ptr, codepoint)
    }

    fun getRecentKanji(): IntArray {
        val ptr = handle
        if (ptr == 0L) return IntArray(0)
        return DaiJishowNative.nativeGetRecentKanji(ptr)
    }

    override fun close() {
        val ptr = handle
        if (ptr != 0L) {
            handle = 0L
            DaiJishowNative.nativeDestroyEngine(ptr)
        }
    }
}
