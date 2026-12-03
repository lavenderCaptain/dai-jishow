package org.daijishow.core

import android.content.Context
import java.io.File

object CorpusLocator {
    private const val DB_FILE_NAME = "daijishow.db"

    /**
     * Resolves a readable filesystem path to `daijishow.db` for SQLite mmap.
     *
     * Lookup order:
     * 1. App `noBackupFilesDir/daijishow.db` (recommended destination for `adb push` or Play Asset Delivery).
     * 2. App `filesDir/daijishow.db`.
     * 3. If an APK asset named `daijishow.db` exists, copies it to `noBackupFilesDir/daijishow.db` once.
     */
    fun resolveOrExtractDatabase(context: Context): File? {
        val target = File(context.noBackupFilesDir, DB_FILE_NAME)
        if (target.exists() && target.length() > 0L) return target

        val fallback = File(context.filesDir, DB_FILE_NAME)
        if (fallback.exists() && fallback.length() > 0L) return fallback

        return try {
            context.assets.open(DB_FILE_NAME).use { input ->
                target.parentFile?.mkdirs()
                target.outputStream().use { output -> input.copyTo(output) }
            }
            if (target.exists() && target.length() > 0L) target else null
        } catch (_: Exception) {
            null
        }
    }

    fun preferredPushDirectory(context: Context): String = context.noBackupFilesDir.absolutePath
}
