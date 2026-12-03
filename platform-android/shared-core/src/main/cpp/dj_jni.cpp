#include <jni.h>
#include <mutex>
#include <string>
#include <vector>
#include "dj_capi.h"

namespace {

struct JniEngineHandle {
    dj_engine_t* engine = nullptr;
    std::mutex mutex;
};

jstring to_jstring(JNIEnv* env, const char* utf8) {
    if (!utf8 || utf8[0] == '\0') {
        return env->NewString(reinterpret_cast<const jchar*>(u""), 0);
    }
    std::vector<jchar> out;
    const auto* p = reinterpret_cast<const uint8_t*>(utf8);
    while (*p != 0) {
        uint32_t cp = 0;
        if (*p < 0x80) {
            cp = *p++;
        } else if ((*p & 0xE0) == 0xC0 && p[1] != 0) {
            cp = ((p[0] & 0x1F) << 6) | (p[1] & 0x3F);
            p += 2;
        } else if ((*p & 0xF0) == 0xE0 && p[1] != 0 && p[2] != 0) {
            cp = ((p[0] & 0x0F) << 12) | ((p[1] & 0x3F) << 6) | (p[2] & 0x3F);
            p += 3;
        } else if ((*p & 0xF8) == 0xF0 && p[1] != 0 && p[2] != 0 && p[3] != 0) {
            cp = ((p[0] & 0x07) << 18) | ((p[1] & 0x3F) << 12) |
                 ((p[2] & 0x3F) << 6) | (p[3] & 0x3F);
            p += 4;
        } else {
            cp = 0xFFFD;
            ++p;
        }
        if (cp <= 0xFFFF) {
            out.push_back(static_cast<jchar>(cp));
        } else {
            cp -= 0x10000;
            out.push_back(static_cast<jchar>(0xD800 + (cp >> 10)));
            out.push_back(static_cast<jchar>(0xDC00 + (cp & 0x3FF)));
        }
    }
    return env->NewString(out.data(), static_cast<jsize>(out.size()));
}

std::string to_utf8(JNIEnv* env, jstring str) {
    if (!str) return {};
    const jsize len = env->GetStringLength(str);
    const jchar* chars = env->GetStringChars(str, nullptr);
    if (!chars) return {};

    std::string out;
    out.reserve(static_cast<size_t>(len) * 2);
    for (jsize i = 0; i < len; ++i) {
        uint32_t cp = chars[i];
        if (cp >= 0xD800 && cp <= 0xDBFF && (i + 1) < len) {
            uint32_t lo = chars[i + 1];
            if (lo >= 0xDC00 && lo <= 0xDFFF) {
                cp = 0x10000 + (((cp - 0xD800) << 10) | (lo - 0xDC00));
                ++i;
            }
        }
        if (cp < 0x80) {
            out.push_back(static_cast<char>(cp));
        } else if (cp < 0x800) {
            out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else if (cp < 0x10000) {
            out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
            out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else {
            out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
            out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
            out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        }
    }
    env->ReleaseStringChars(str, chars);
    return out;
}

jobject make_word_hit(JNIEnv* env, jclass cls, jmethodID ctor, const dj_word_hit_t& h) {
    jstring kanji = to_jstring(env, h.kanji_head);
    jstring kana = to_jstring(env, h.kana_head);
    jstring alt = to_jstring(env, h.alt_forms);
    jstring gloss = to_jstring(env, h.primary_gloss);
    jobject obj = env->NewObject(
        cls,
        ctor,
        static_cast<jlong>(h.entry_id),
        kanji,
        kana,
        alt,
        gloss,
        static_cast<jlong>(h.pos_mask),
        static_cast<jint>(h.pitch_accent),
        static_cast<jlong>(h.freq_rank),
        static_cast<jlong>(h.pair_entry_id),
        static_cast<jboolean>(h.is_name ? JNI_TRUE : JNI_FALSE)
    );
    env->DeleteLocalRef(kanji);
    env->DeleteLocalRef(kana);
    env->DeleteLocalRef(alt);
    env->DeleteLocalRef(gloss);
    return obj;
}

} // namespace

extern "C" {

JNIEXPORT jlong JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeCreateEngine(
    JNIEnv* env, jclass, jstring jDbPath) {
    std::string dbPath = to_utf8(env, jDbPath);
    dj_engine_t* engine = dj_engine_create(dbPath.c_str());
    if (!engine) return 0;
    auto* handle = new JniEngineHandle();
    handle->engine = engine;
    return reinterpret_cast<jlong>(handle);
}

JNIEXPORT void JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeDestroyEngine(
    JNIEnv*, jclass, jlong handlePtr) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    if (!handle) return;
    {
        std::lock_guard<std::mutex> lock(handle->mutex);
        if (handle->engine) {
            dj_engine_destroy(handle->engine);
            handle->engine = nullptr;
        }
    }
    delete handle;
}

JNIEXPORT jobjectArray JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeSearchWords(
    JNIEnv* env, jclass, jlong handlePtr, jstring jQuery, jint mode, jboolean includeNames, jint limit) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    jclass hitCls = env->FindClass("org/daijishow/core/WordHit");
    if (!handle || !hitCls) return nullptr;
    jmethodID ctor = env->GetMethodID(
        hitCls,
        "<init>",
        "(JLjava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;JIJJZ)V"
    );
    if (!ctor) return nullptr;

    std::string query = to_utf8(env, jQuery);
    std::lock_guard<std::mutex> lock(handle->mutex);
    if (!handle->engine) return env->NewObjectArray(0, hitCls, nullptr);

    const dj_word_hit_t* hits = nullptr;
    size_t count = dj_dict_search(
        handle->engine,
        query.c_str(),
        static_cast<dj_search_mode_t>(mode),
        includeNames == JNI_TRUE,
        static_cast<size_t>(limit > 0 ? limit : 50),
        &hits
    );

    jobjectArray arr = env->NewObjectArray(static_cast<jsize>(count), hitCls, nullptr);
    for (size_t i = 0; i < count; ++i) {
        jobject item = make_word_hit(env, hitCls, ctor, hits[i]);
        env->SetObjectArrayElement(arr, static_cast<jsize>(i), item);
        env->DeleteLocalRef(item);
    }
    return arr;
}

JNIEXPORT jobject JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeGetEntryDetail(
    JNIEnv* env, jclass, jlong handlePtr, jlong entryId) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    if (!handle) return nullptr;

    jclass hitCls = env->FindClass("org/daijishow/core/WordHit");
    jclass rubyCls = env->FindClass("org/daijishow/core/RubyCell");
    jclass senseCls = env->FindClass("org/daijishow/core/SenseItem");
    jclass tokCls = env->FindClass("org/daijishow/core/SentenceToken");
    jclass sentCls = env->FindClass("org/daijishow/core/ExampleSentence");
    jclass detailCls = env->FindClass("org/daijishow/core/EntryDetail");
    if (!hitCls || !rubyCls || !senseCls || !tokCls || !sentCls || !detailCls) return nullptr;

    jmethodID hitCtor = env->GetMethodID(
        hitCls, "<init>", "(JLjava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;JIJJZ)V");
    jmethodID rubyCtor = env->GetMethodID(
        rubyCls, "<init>", "(Ljava/lang/String;Ljava/lang/String;I)V");
    jmethodID senseCtor = env->GetMethodID(
        senseCls, "<init>", "(IJLjava/lang/String;Ljava/lang/String;)V");
    jmethodID tokCtor = env->GetMethodID(
        tokCls, "<init>", "(IIJLjava/lang/String;)V");
    jmethodID sentCtor = env->GetMethodID(
        sentCls, "<init>", "(JLjava/lang/String;Ljava/lang/String;[Lorg/daijishow/core/SentenceToken;)V");
    jmethodID detailCtor = env->GetMethodID(
        detailCls,
        "<init>",
        "(Lorg/daijishow/core/WordHit;Ljava/lang/String;Ljava/lang/String;[Lorg/daijishow/core/RubyCell;[Lorg/daijishow/core/SenseItem;[Lorg/daijishow/core/ExampleSentence;)V"
    );

    std::lock_guard<std::mutex> lock(handle->mutex);
    if (!handle->engine) return nullptr;

    dj_entry_detail_t detail{};
    if (!dj_dict_get_entry_detail(handle->engine, static_cast<uint32_t>(entryId), &detail)) {
        return nullptr;
    }

    jobject headerObj = make_word_hit(env, hitCls, hitCtor, detail.header);
    jstring pairedKanji = to_jstring(env, detail.paired_kanji);
    jstring pairedKana = to_jstring(env, detail.paired_kana);

    jobjectArray rubies = env->NewObjectArray(static_cast<jsize>(detail.ruby_cell_count), rubyCls, nullptr);
    for (size_t i = 0; i < detail.ruby_cell_count; ++i) {
        jstring surf = to_jstring(env, detail.ruby_cells[i].surface);
        jstring furi = to_jstring(env, detail.ruby_cells[i].furigana);
        jobject cell = env->NewObject(rubyCls, rubyCtor, surf, furi, static_cast<jint>(detail.ruby_cells[i].kanji_cp));
        env->SetObjectArrayElement(rubies, static_cast<jsize>(i), cell);
        env->DeleteLocalRef(surf);
        env->DeleteLocalRef(furi);
        env->DeleteLocalRef(cell);
    }

    jobjectArray senses = env->NewObjectArray(static_cast<jsize>(detail.sense_count), senseCls, nullptr);
    for (size_t i = 0; i < detail.sense_count; ++i) {
        jstring enG = to_jstring(env, detail.senses[i].en_glosses);
        jstring jaG = to_jstring(env, detail.senses[i].ja_glosses);
        jobject sense = env->NewObject(
            senseCls,
            senseCtor,
            static_cast<jint>(detail.senses[i].sense_idx),
            static_cast<jlong>(detail.senses[i].pos_mask),
            enG,
            jaG
        );
        env->SetObjectArrayElement(senses, static_cast<jsize>(i), sense);
        env->DeleteLocalRef(enG);
        env->DeleteLocalRef(jaG);
        env->DeleteLocalRef(sense);
    }

    jobjectArray sents = env->NewObjectArray(static_cast<jsize>(detail.sentence_count), sentCls, nullptr);
    for (size_t i = 0; i < detail.sentence_count; ++i) {
        const auto& s = detail.sentences[i];
        jobjectArray toks = env->NewObjectArray(static_cast<jsize>(s.token_count), tokCls, nullptr);
        for (size_t t = 0; t < s.token_count; ++t) {
            jstring rk = to_jstring(env, s.tokens[t].kana_reading);
            jobject tok = env->NewObject(
                tokCls,
                tokCtor,
                static_cast<jint>(s.tokens[t].utf16_offset),
                static_cast<jint>(s.tokens[t].utf16_length),
                static_cast<jlong>(s.tokens[t].entry_id),
                rk
            );
            env->SetObjectArrayElement(toks, static_cast<jsize>(t), tok);
            env->DeleteLocalRef(rk);
            env->DeleteLocalRef(tok);
        }
        jstring jp = to_jstring(env, s.jp_text);
        jstring en = to_jstring(env, s.en_text);
        jobject sentObj = env->NewObject(sentCls, sentCtor, static_cast<jlong>(s.sent_id), jp, en, toks);
        env->SetObjectArrayElement(sents, static_cast<jsize>(i), sentObj);
        env->DeleteLocalRef(jp);
        env->DeleteLocalRef(en);
        env->DeleteLocalRef(toks);
        env->DeleteLocalRef(sentObj);
    }

    jobject result = env->NewObject(detailCls, detailCtor, headerObj, pairedKanji, pairedKana, rubies, senses, sents);
    env->DeleteLocalRef(headerObj);
    env->DeleteLocalRef(pairedKanji);
    env->DeleteLocalRef(pairedKana);
    env->DeleteLocalRef(rubies);
    env->DeleteLocalRef(senses);
    env->DeleteLocalRef(sents);
    return result;
}

JNIEXPORT jobject JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeGetKanjiDetail(
    JNIEnv* env, jclass, jlong handlePtr, jint codepoint) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    if (!handle) return nullptr;

    jclass pointCls = env->FindClass("org/daijishow/core/StrokePoint");
    jclass polyCls = env->FindClass("org/daijishow/core/StrokePolyline");
    jclass detailCls = env->FindClass("org/daijishow/core/KanjiDetail");
    if (!pointCls || !polyCls || !detailCls) return nullptr;

    jmethodID pointCtor = env->GetMethodID(pointCls, "<init>", "(FF)V");
    jmethodID polyCtor = env->GetMethodID(polyCls, "<init>", "([Lorg/daijishow/core/StrokePoint;)V");
    jmethodID detailCtor = env->GetMethodID(
        detailCls,
        "<init>",
        "(ILjava/lang/String;IIIJIIIILjava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;[Lorg/daijishow/core/StrokePolyline;)V"
    );

    std::lock_guard<std::mutex> lock(handle->mutex);
    if (!handle->engine) return nullptr;

    dj_kanji_detail_t k{};
    if (!dj_kanji_get_detail(handle->engine, static_cast<uint32_t>(codepoint), &k)) {
        return nullptr;
    }

    jobjectArray polys = env->NewObjectArray(static_cast<jsize>(k.polyline_count), polyCls, nullptr);
    for (size_t i = 0; i < k.polyline_count; ++i) {
        const auto& p = k.stroke_polylines[i];
        jobjectArray pts = env->NewObjectArray(static_cast<jsize>(p.point_count), pointCls, nullptr);
        for (size_t j = 0; j < p.point_count; ++j) {
            jobject pt = env->NewObject(pointCls, pointCtor, p.points[j].x, p.points[j].y);
            env->SetObjectArrayElement(pts, static_cast<jsize>(j), pt);
            env->DeleteLocalRef(pt);
        }
        jobject poly = env->NewObject(polyCls, polyCtor, pts);
        env->SetObjectArrayElement(polys, static_cast<jsize>(i), poly);
        env->DeleteLocalRef(pts);
        env->DeleteLocalRef(poly);
    }

    jstring glyph = to_jstring(env, k.utf8_glyph);
    jstring onR = to_jstring(env, k.on_readings);
    jstring kunR = to_jstring(env, k.kun_readings);
    jstring meanings = to_jstring(env, k.meanings);
    jstring compRad = to_jstring(env, k.component_radicals);

    jobject result = env->NewObject(
        detailCls,
        detailCtor,
        static_cast<jint>(k.codepoint),
        glyph,
        static_cast<jint>(k.strokes),
        static_cast<jint>(k.grade),
        static_cast<jint>(k.jlpt),
        static_cast<jlong>(k.freq_rank),
        static_cast<jint>(k.radical_id),
        static_cast<jint>(k.skip_code),
        static_cast<jint>(k.four_corner),
        static_cast<jint>(k.kyujitai_cp),
        onR,
        kunR,
        meanings,
        compRad,
        polys
    );
    env->DeleteLocalRef(glyph);
    env->DeleteLocalRef(onR);
    env->DeleteLocalRef(kunR);
    env->DeleteLocalRef(meanings);
    env->DeleteLocalRef(compRad);
    env->DeleteLocalRef(polys);
    return result;
}

JNIEXPORT jobject JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeSolveFisheye(
    JNIEnv* env,
    jclass,
    jlong handlePtr,
    jint centerCodepoint,
    jint mode,
    jboolean includeNames,
    jboolean hasFocus,
    jfloat focusX,
    jfloat focusY,
    jfloat aspectRatio,
    jint maxPerSide) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    if (!handle) return nullptr;

    jclass nodeCls = env->FindClass("org/daijishow/core/FisheyeNode");
    jclass resCls = env->FindClass("org/daijishow/core/FisheyeResult");
    if (!nodeCls || !resCls) return nullptr;

    jmethodID nodeCtor = env->GetMethodID(
        nodeCls,
        "<init>",
        "(ILjava/lang/String;IIZJLjava/lang/String;Ljava/lang/String;Ljava/lang/String;FFFFF)V"
    );
    jmethodID resCtor = env->GetMethodID(
        resCls,
        "<init>",
        "([Lorg/daijishow/core/FisheyeNode;II)V"
    );

    std::lock_guard<std::mutex> lock(handle->mutex);
    if (!handle->engine) {
        jobjectArray empty = env->NewObjectArray(0, nodeCls, nullptr);
        return env->NewObject(resCls, resCtor, empty, 0, 0);
    }

    size_t leftOverflow = 0;
    size_t rightOverflow = 0;
    const dj_fisheye_node_t* nodes = nullptr;
    size_t count = dj_graph_solve_fisheye(
        handle->engine,
        static_cast<uint32_t>(centerCodepoint),
        static_cast<dj_fisheye_mode_t>(mode),
        includeNames == JNI_TRUE,
        hasFocus == JNI_TRUE,
        focusX,
        focusY,
        aspectRatio,
        static_cast<size_t>(maxPerSide > 0 ? maxPerSide : 7),
        &leftOverflow,
        &rightOverflow,
        &nodes
    );

    jobjectArray arr = env->NewObjectArray(static_cast<jsize>(count), nodeCls, nullptr);
    for (size_t i = 0; i < count; ++i) {
        const auto& n = nodes[i];
        jstring glyph = to_jstring(env, n.utf8_glyph);
        jstring word = to_jstring(env, n.compound_word);
        jstring kana = to_jstring(env, n.compound_kana);
        jstring gloss = to_jstring(env, n.compound_gloss);
        jobject nodeObj = env->NewObject(
            nodeCls,
            nodeCtor,
            static_cast<jint>(n.codepoint),
            glyph,
            static_cast<jint>(n.side),
            static_cast<jint>(n.commonality_tier),
            static_cast<jboolean>(n.is_overflow_preview != 0 ? JNI_TRUE : JNI_FALSE),
            static_cast<jlong>(n.top_entry_id),
            word,
            kana,
            gloss,
            n.share_pct,
            n.norm_x,
            n.norm_y,
            n.scale,
            n.opacity
        );
        env->SetObjectArrayElement(arr, static_cast<jsize>(i), nodeObj);
        env->DeleteLocalRef(glyph);
        env->DeleteLocalRef(word);
        env->DeleteLocalRef(kana);
        env->DeleteLocalRef(gloss);
        env->DeleteLocalRef(nodeObj);
    }

    jobject result = env->NewObject(
        resCls,
        resCtor,
        arr,
        static_cast<jint>(leftOverflow),
        static_cast<jint>(rightOverflow)
    );
    env->DeleteLocalRef(arr);
    return result;
}

JNIEXPORT jintArray JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeSearchRadicals(
    JNIEnv* env,
    jclass,
    jlong handlePtr,
    jintArray radicalIds,
    jint targetStrokes,
    jint strokeTolerance) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    if (!handle) return env->NewIntArray(0);

    std::vector<uint8_t> rads;
    if (radicalIds) {
        const jsize len = env->GetArrayLength(radicalIds);
        jint* elems = env->GetIntArrayElements(radicalIds, nullptr);
        if (elems) {
            for (jsize i = 0; i < len; ++i) {
                rads.push_back(static_cast<uint8_t>(elems[i]));
            }
            env->ReleaseIntArrayElements(radicalIds, elems, JNI_ABORT);
        }
    }

    std::lock_guard<std::mutex> lock(handle->mutex);
    if (!handle->engine) return env->NewIntArray(0);

    const uint32_t* cps = nullptr;
    size_t count = dj_kanji_search_radicals(
        handle->engine,
        rads.empty() ? nullptr : rads.data(),
        rads.size(),
        static_cast<int16_t>(targetStrokes),
        static_cast<int8_t>(strokeTolerance),
        &cps
    );

    jintArray out = env->NewIntArray(static_cast<jsize>(count));
    if (count > 0 && cps) {
        std::vector<jint> tmp(count);
        for (size_t i = 0; i < count; ++i) {
            tmp[i] = static_cast<jint>(cps[i]);
        }
        env->SetIntArrayRegion(out, 0, static_cast<jsize>(count), tmp.data());
    }
    return out;
}

JNIEXPORT void JNICALL
Java_org_daijishow_core_DaiJishowNative_nativePushRecentKanji(
    JNIEnv*, jclass, jlong handlePtr, jint codepoint) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    if (!handle) return;
    std::lock_guard<std::mutex> lock(handle->mutex);
    if (handle->engine) {
        dj_state_push_recent_kanji(handle->engine, static_cast<uint32_t>(codepoint));
    }
}

JNIEXPORT jintArray JNICALL
Java_org_daijishow_core_DaiJishowNative_nativeGetRecentKanji(
    JNIEnv* env, jclass, jlong handlePtr) {
    auto* handle = reinterpret_cast<JniEngineHandle*>(handlePtr);
    if (!handle) return env->NewIntArray(0);
    std::lock_guard<std::mutex> lock(handle->mutex);
    if (!handle->engine) return env->NewIntArray(0);

    uint32_t six[6]{};
    size_t n = dj_state_get_recent_kanji(handle->engine, six);
    jintArray out = env->NewIntArray(static_cast<jsize>(n));
    if (n > 0) {
        jint tmp[6];
        for (size_t i = 0; i < n; ++i) tmp[i] = static_cast<jint>(six[i]);
        env->SetIntArrayRegion(out, 0, static_cast<jsize>(n), tmp);
    }
    return out;
}

} // extern "C"
