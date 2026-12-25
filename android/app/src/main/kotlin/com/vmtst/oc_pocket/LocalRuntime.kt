package com.vmtst.oc_pocket

import android.content.Context
import android.net.Uri
import android.os.Build
import android.system.Os
import android.provider.OpenableColumns
import android.util.Log
import org.apache.commons.compress.archivers.tar.TarArchiveEntry
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.archivers.tar.TarArchiveOutputStream
import org.apache.commons.compress.archivers.tar.TarConstants
import org.apache.commons.compress.compressors.gzip.GzipCompressorInputStream
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.FilterInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Paths
import java.nio.file.attribute.PosixFileAttributes
import java.nio.file.attribute.PosixFilePermission
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.exp

class LocalRuntime(
    private val context: Context,
    private val emitLog: (String) -> Unit,
    private val emitTerminal: (String) -> Unit = {},
    private val emitBackup: (Map<String, Any>) -> Unit = {},
) {
    companion object {
        const val PORT = 4097
        private const val ROOTFS_VERSION = "oc-pocket-rootfs-v1"
        private const val ASSET_PATH = "runtime/rootfs.pak"
        private const val MAX_LOG_LINES = 800
    }

    @Volatile private var phase: String = "idle"
    @Volatile private var restoring = false
    @Volatile private var backingUp = false
    @Volatile private var message: String = ""
    @Volatile private var error: String? = null
    @Volatile private var process: Process? = null
    @Volatile private var stopping = false
    @Volatile private var healthChecks = 0
    @Volatile private var lastHealthError = ""
    @Volatile private var startedAt = 0L
    @Volatile private var extractedCount = 0
    @Volatile private var startupProgress = 0.0
    @Volatile private var terminalProcess: Process? = null
    @Volatile private var terminalRun = 0

    private val baseDir = File(context.filesDir, "runtime")
    private val rootfsDir = File(baseDir, "rootfs")
    private val tmpDir = File(baseDir, "tmp")
    private val worker = Executors.newSingleThreadExecutor()
    private val logBuffer = ArrayDeque<String>()
    private val logLock = Any()
    private val timeFormat = SimpleDateFormat("HH:mm:ss.SSS", Locale.US)

    private val nativeLibDir: File get() = File(context.applicationInfo.nativeLibraryDir)
    private val prootFile: File get() = File(nativeLibDir, "libproot.so")
    private val loaderFile: File get() = File(nativeLibDir, "libproot_loader.so")

    fun status(): Map<String, Any> = mapOf(
        "phase" to phase,
        "message" to message,
        "port" to PORT,
        "error" to (error ?: ""),
        "alive" to (process?.isAlive ?: false),
        "restoring" to restoring,
        "backingUp" to backingUp,
        "rootfsReady" to (File(rootfsDir, ".oc_pocket_rootfs").exists() && File(rootfsDir, "usr/local/bin/opencode").exists()),
        "progress" to startupProgress.coerceIn(0.0, 1.0),
    )

    fun diagnostics(): Map<String, Any> {
        val p = process
        val assetList = try {
            context.assets.list("runtime")?.toList() ?: emptyList()
        } catch (_: Throwable) {
            emptyList()
        }
        val marker = File(rootfsDir, ".oc_pocket_rootfs")
        val logs = synchronized(logLock) { logBuffer.toList() }
        val map = linkedMapOf<String, Any>(
            "phase" to phase,
            "message" to message,
            "error" to (error ?: ""),
            "port" to PORT,
            "pid" to pidOf(p),
            "alive" to (p?.isAlive ?: false),
            "stopping" to stopping,
            "startedAt" to startedAt,
            "uptimeSec" to if (startedAt > 0) (System.currentTimeMillis() - startedAt) / 1000 else 0,
            "healthChecks" to healthChecks,
            "lastHealthError" to lastHealthError,
            "extractedCount" to extractedCount,
            "abi" to Build.SUPPORTED_ABIS.joinToString(","),
            "nativeLibDir" to nativeLibDir.absolutePath,
            "prootPresent" to prootFile.exists(),
            "loaderPresent" to loaderFile.exists(),
            "nativeLibs" to (nativeLibDir.list()?.filter { it.startsWith("libproot") || it.startsWith("libtalloc") || it.startsWith("libandroid-shmem") } ?: emptyList()),
            "assetsRuntime" to assetList.joinToString(","),
            "rootfsDir" to rootfsDir.absolutePath,
            "rootfsMarker" to (if (marker.exists()) marker.readText().trim() else "missing"),
            "rootfsOpencode" to File(rootfsDir, "usr/local/bin/opencode").exists(),
            "logs" to logs,
        )
        return map
    }

    fun start() {
        if (restoring || backingUp) {
            log("start() ignored, maintenance in progress")
            return
        }
        if (phase == "extracting" || phase == "starting" || phase == "ready") {
            log("start() ignored, phase=$phase")
            return
        }
        log("start() requested, abi=${Build.SUPPORTED_ABIS.joinToString()}")
        if (!Build.SUPPORTED_64_BIT_ABIS.contains("arm64-v8a")) {
            phase = "failed"
            message = "不支持的设备架构"
            error = "本机容器仅支持 arm64 设备（当前: ${Build.SUPPORTED_ABIS.joinToString()}）"
            log("start() failed: $error")
            return
        }
        if (!prootFile.exists()) {
            phase = "failed"
            message = "缺少运行组件"
            error = "未找到 proot 运行库：${prootFile.absolutePath}"
            log("start() failed: $error")
            return
        }
        if (!loaderFile.exists()) {
            phase = "failed"
            message = "缺少运行组件"
            error = "未找到 proot loader：${loaderFile.absolutePath}"
            log("start() failed: $error")
            return
        }
        stopping = false
        error = null
        startedAt = System.currentTimeMillis()
        startupProgress = 0.0
        healthChecks = 0
        lastHealthError = ""
        phase = "extracting"
        message = "正在准备容器"
        log("start() accepted, baseDir=${baseDir.absolutePath}, nativeLibDir=${nativeLibDir.absolutePath}")
        worker.execute {
            try {
                prepare()
                launch()
            } catch (t: Throwable) {
                log("FATAL prepare/launch: ${t.javaClass.name}: ${t.message}")
                log(t.stackTraceToString())
                phase = "failed"
                message = "容器启动失败"
                error = t.message ?: t.javaClass.simpleName
            }
        }
    }

    fun stop() {
        log("stop() requested, phase=$phase")
        stopping = true
        OcKeepAliveService.stop(context)
        val p = process
        process = null
        worker.execute {
            try {
                val pid = pidOf(p)
                p?.destroy()
                if (pid > 0) {
                    try {
                        Os.kill(pid, 9)
                    } catch (t: Throwable) {
                        log("Os.kill($pid) failed: ${t.message}")
                    }
                }
                log("process destroyed, pid=$pid")
            } catch (t: Throwable) {
                log("stop() error: ${t.message}")
            }
            if (phase != "failed") {
                phase = "stopped"
                message = "容器已停止"
            }
            log("容器已停止")
        }
    }

    fun listLocalBackups(): List<Map<String, Any>> = BackupPaths.list(context).map { it.toMap() }

    fun backupRootfsLocal(name: String, opencodeVersion: String, done: (String?) -> Unit) {
        if (!validBackupName(name)) {
            done("invalid")
            return
        }
        val dir = BackupPaths.localDir(context)
        val target = File(dir, name)
        runBackup(
            opencodeVersion = opencodeVersion,
            done = done,
            cleanup = {
                try {
                    target.delete()
                } catch (_: Throwable) {
                }
            },
            label = "local:${target.absolutePath}",
        ) { version ->
            BufferedOutputStream(FileOutputStream(target), 1 shl 20).use { output -> writeBackupImage(output, version) }
        }
    }

    fun restoreRootfsLocal(name: String, done: (String?) -> Unit) {
        if (!validBackupName(name)) {
            done("invalid")
            return
        }
        val file = File(BackupPaths.localDir(context), name)
        if (!file.isFile) {
            done("local_not_found")
            return
        }
        runRestore(done) { onTotal, consume ->
            onTotal(file.length())
            FileInputStream(file).use { input -> consume(input) }
        }
    }

    private fun validBackupName(name: String): Boolean {
        return name.isNotBlank() && name != "." && name != ".." && !name.contains('/') && !name.contains('\\')
    }

    fun backupRootfsUri(uri: Uri, opencodeVersion: String, done: (String?) -> Unit) {
        runBackup(
            opencodeVersion = opencodeVersion,
            done = done,
            cleanup = {
                try {
                    context.contentResolver.delete(uri, null, null)
                } catch (_: Throwable) {
                }
            },
            label = "uri=$uri",
        ) { version ->
            val raw = context.contentResolver.openOutputStream(uri, "wt") ?: error("open_failed")
            BufferedOutputStream(raw, 1 shl 20).use { output -> writeBackupImage(output, version) }
        }
    }

    fun backupRootfsRemote(
        config: RemoteBackupConfig,
        name: String,
        opencodeVersion: String,
        done: (String?) -> Unit,
    ) {
        runBackup(
            opencodeVersion = opencodeVersion,
            done = done,
            cleanup = {},
            label = "remote:${config.protocol}://${config.host}/${config.normalizedPath}/$name",
        ) { version ->
            RemoteBackupStore.upload(config, name) { raw ->
                BufferedOutputStream(raw, 1 shl 20).use { output -> writeBackupImage(output, version) }
            }
        }
    }

    private fun runBackup(
        opencodeVersion: String,
        done: (String?) -> Unit,
        cleanup: () -> Unit,
        label: String,
        write: (String) -> Unit,
    ) {
        if (restoring || backingUp) {
            done("busy")
            return
        }
        if ((process?.isAlive ?: false) || phase == "extracting" || phase == "starting" || phase == "ready") {
            done("runtime_busy")
            return
        }
        val marker = File(rootfsDir, ".oc_pocket_rootfs")
        if (!marker.exists() || !File(rootfsDir, "usr/local/bin/opencode").exists()) {
            done("not_ready")
            return
        }
        backingUp = true
        emitBackup(mapOf("stage" to "backup", "done" to 0, "total" to 1))
        worker.execute {
            try {
                write(opencodeVersion)
                backingUp = false
                log("backupRootfs: wrote image to $label")
                done(null)
            } catch (t: Throwable) {
                log("backupRootfs failed: ${t.javaClass.name}: ${t.message}")
                backingUp = false
                try {
                    cleanup()
                } catch (_: Throwable) {
                }
                val code = when (t) {
                    is RemoteStoreException -> t.code
                    else -> if (t.message == "open_failed") "open_failed" else "backup_failed"
                }
                emitBackup(mapOf("stage" to "failed", "done" to 0, "total" to 0))
                done(code)
            }
        }
    }

    private fun writeBackupImage(output: OutputStream, opencodeVersion: String) {
        val marker = File(rootfsDir, ".oc_pocket_rootfs")
        val runtimeVersion = try {
            marker.readText().trim().ifEmpty { "oc-pocket-rootfs-v1" }
        } catch (_: Throwable) {
            "oc-pocket-rootfs-v1"
        }
        val meta = JSONObject()
            .put("format", "oc-pocket-rootfs")
            .put("version", 1)
            .put("runtimeVersion", runtimeVersion)
            .apply {
                if (opencodeVersion.isNotBlank()) put("opencodeVersion", opencodeVersion)
                put("createdAt", System.currentTimeMillis())
            }
            .toString()
            .toByteArray(Charsets.UTF_8)
        val entries = ArrayList<BackupEntry>()
        collectBackupEntries(rootfsDir, "", entries)
        val total = entries.size + 1
        TarArchiveOutputStream(output).use { tar ->
            tar.setLongFileMode(TarArchiveOutputStream.LONGFILE_POSIX)
            tar.setBigNumberMode(TarArchiveOutputStream.BIGNUMBER_POSIX)
            tar.setAddPaxHeadersForNonAsciiNames(true)
            val created = System.currentTimeMillis()
            val metaEntry = TarArchiveEntry(".oc-pocket-backup.json", TarConstants.LF_NORMAL)
            metaEntry.setMode(0x1A4)
            metaEntry.setSize(meta.size.toLong())
            metaEntry.setModTime(Date(created))
            tar.putArchiveEntry(metaEntry)
            tar.write(meta)
            tar.closeArchiveEntry()
            var written = 1
            emitBackup(mapOf("stage" to "backup", "done" to written, "total" to total))
            for (item in entries) {
                val entry = when (item.kind) {
                    '5' -> TarArchiveEntry(item.name, TarConstants.LF_DIR)
                    '2' -> TarArchiveEntry(item.name, TarConstants.LF_SYMLINK)
                    else -> TarArchiveEntry(item.name, TarConstants.LF_NORMAL)
                }
                entry.setMode(item.mode)
                entry.setModTime(Date(item.modifiedSec * 1000L))
                if (item.kind == '2') entry.setLinkName(item.linkTarget ?: "")
                if (item.kind == '0') entry.setSize(item.size)
                tar.putArchiveEntry(entry)
                if (item.kind == '0') {
                    item.file.inputStream().use { input -> input.copyTo(tar, 1 shl 18) }
                }
                tar.closeArchiveEntry()
                written++
                if (written % 64 == 0 || written == total) {
                    emitBackup(mapOf("stage" to "backup", "done" to written, "total" to total))
                }
            }
            tar.finish()
        }
    }

    private fun collectBackupEntries(dir: File, prefix: String, out: MutableList<BackupEntry>) {
        val children = dir.listFiles() ?: return
        children.sortBy { it.name }
        for (child in children) {
            val rel = if (prefix.isEmpty()) child.name else "$prefix/${child.name}"
            val attrs = try {
                Files.readAttributes(child.toPath(), PosixFileAttributes::class.java, LinkOption.NOFOLLOW_LINKS)
            } catch (_: Throwable) {
                continue
            }
            val modifiedSec = try {
                attrs.lastModifiedTime().toMillis() / 1000L
            } catch (_: Throwable) {
                0L
            }
            val isLink = Files.isSymbolicLink(child.toPath())
            when {
                isLink -> {
                    val target = try {
                        Files.readSymbolicLink(child.toPath()).toString()
                    } catch (_: Throwable) {
                        null
                    }
                    if (target != null) {
                        out.add(BackupEntry(child, rel, '2', 0x1FF, 0L, modifiedSec, target))
                    }
                }
                attrs.isDirectory -> {
                    out.add(BackupEntry(child, "$rel/", '5', permissionsToMode(attrs.permissions()), 0L, modifiedSec, null))
                    collectBackupEntries(child, rel, out)
                }
                attrs.isRegularFile -> {
                    out.add(BackupEntry(child, rel, '0', permissionsToMode(attrs.permissions()), attrs.size(), modifiedSec, null))
                }
            }
        }
    }

    private fun permissionsToMode(perms: Set<PosixFilePermission>): Int {
        var mode = 0
        if (PosixFilePermission.OWNER_READ in perms) mode = mode or 0x100
        if (PosixFilePermission.OWNER_WRITE in perms) mode = mode or 0x080
        if (PosixFilePermission.OWNER_EXECUTE in perms) mode = mode or 0x040
        if (PosixFilePermission.GROUP_READ in perms) mode = mode or 0x020
        if (PosixFilePermission.GROUP_WRITE in perms) mode = mode or 0x010
        if (PosixFilePermission.GROUP_EXECUTE in perms) mode = mode or 0x008
        if (PosixFilePermission.OTHERS_READ in perms) mode = mode or 0x004
        if (PosixFilePermission.OTHERS_WRITE in perms) mode = mode or 0x002
        if (PosixFilePermission.OTHERS_EXECUTE in perms) mode = mode or 0x001
        return mode
    }

    private data class BackupEntry(
        val file: File,
        val name: String,
        val kind: Char,
        val mode: Int,
        val size: Long,
        val modifiedSec: Long,
        val linkTarget: String?,
    )

    fun restoreRootfsUri(uri: Uri, done: (String?) -> Unit) {
        runRestore(done) { onTotal, consume ->
            var total = 0L
            try {
                context.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val index = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (index >= 0 && !cursor.isNull(index)) total = maxOf(0L, cursor.getLong(index))
                    }
                }
            } catch (_: Throwable) {
            }
            onTotal(total)
            val raw = context.contentResolver.openInputStream(uri) ?: error("open_failed")
            consume(raw)
        }
    }

    fun restoreRootfsRemote(config: RemoteBackupConfig, name: String, done: (String?) -> Unit) {
        runRestore(done) { onTotal, consume ->
            RemoteBackupStore.download(config, name) { input, size ->
                onTotal(size)
                consume(input)
            }
        }
    }

    fun listRemoteBackups(config: RemoteBackupConfig, done: (List<Map<String, Any>>?, String?, String?) -> Unit) {
        Thread({
            try {
                val files = RemoteBackupStore.list(config).map { it.toMap() }
                done(files, null, null)
            } catch (t: Throwable) {
                log("listRemoteBackups failed: ${t.javaClass.name}: ${t.message}")
                val code = if (t is RemoteStoreException) t.code else "remote_failed"
                done(null, code, t.message)
            }
        }, "oc-remote-list").start()
    }

    private fun runRestore(
        done: (String?) -> Unit,
        read: (onTotal: (Long) -> Unit, consume: (InputStream) -> Unit) -> Unit,
    ) {
        if (restoring || backingUp) {
            done("busy")
            return
        }
        if ((process?.isAlive ?: false) || phase == "extracting" || phase == "starting" || phase == "ready") {
            done("runtime_busy")
            return
        }
        restoring = true
        error = null
        message = "正在还原容器"
        emitBackup(mapOf("stage" to "preparing", "done" to 0L, "total" to 0L))
        worker.execute {
            val staging = File(baseDir, "rootfs.restore")
            val retired = File(baseDir, "rootfs.old")
            try {
                baseDir.mkdirs()
                tmpDir.mkdirs()
                deleteRecursively(staging)
                if (!staging.mkdirs() && !staging.isDirectory) error("staging_failed")
                var total = 0L
                var count = 0
                var lastReport = 0L
                read(
                    { size -> total = maxOf(0L, size) },
                    { raw ->
                        val counting = CountingInputStream(BufferedInputStream(raw, 1 shl 20))
                        counting.use { input ->
                            TarArchiveInputStream(input).use { tar ->
                                var entry: TarArchiveEntry? = tar.nextEntry
                                val stagingRoot = staging.canonicalPath + File.separator
                                while (entry != null) {
                                    val name = entry.name.trimStart('/')
                                    if (name.isNotEmpty()) {
                                        val out = File(staging, name)
                                        if (!out.canonicalPath.startsWith(stagingRoot) && out.canonicalPath != staging.canonicalPath) {
                                            throw SecurityException("invalid path: ${entry.name}")
                                        }
                                        when {
                                            entry.isDirectory -> {
                                                if (!out.exists() && !out.mkdirs()) error("mkdir_failed")
                                            }
                                            entry.isSymbolicLink -> {
                                                out.parentFile?.mkdirs()
                                                try {
                                                    Files.deleteIfExists(out.toPath())
                                                } catch (_: Throwable) {
                                                }
                                                Files.createSymbolicLink(out.toPath(), Paths.get(entry.linkName))
                                            }
                                            entry.isLink -> {
                                                out.parentFile?.mkdirs()
                                                val src = File(staging, entry.linkName.trimStart('/'))
                                                if (!src.canonicalPath.startsWith(stagingRoot)) throw SecurityException("invalid link")
                                                try {
                                                    if (src.exists()) Files.createLink(out.toPath(), src.toPath())
                                                } catch (_: Throwable) {
                                                    if (src.exists()) src.copyTo(out, overwrite = true)
                                                }
                                            }
                                            entry.isFile -> {
                                                out.parentFile?.mkdirs()
                                                FileOutputStream(out).use { fos -> tar.copyTo(fos, 1 shl 18) }
                                                applyMode(out, entry.mode)
                                            }
                                        }
                                        count++
                                    }
                                    val now = counting.count
                                    if (now - lastReport >= 512 * 1024) {
                                        lastReport = now
                                        emitBackup(mapOf("stage" to "extract", "done" to now, "total" to total, "entries" to count))
                                    }
                                    entry = tar.nextEntry
                                }
                            }
                        }
                    },
                )
                val metaFile = File(staging, ".oc-pocket-backup.json")
                check(metaFile.isFile) { "missing_metadata" }
                val meta = JSONObject(metaFile.readText())
                check(meta.optString("format") == "oc-pocket-rootfs") { "unsupported_format" }
                check(meta.optString("runtimeVersion").isNotBlank()) { "missing_version" }
                metaFile.delete()
                check(File(staging, "root").isDirectory) { "missing_root" }
                check(File(staging, "usr/local/bin/opencode").exists()) { "missing_opencode" }
                emitBackup(mapOf("stage" to "swap", "done" to total, "total" to total))
                try {
                    deleteRecursively(retired)
                } catch (_: Throwable) {
                }
                if (rootfsDir.exists() && !rootfsDir.renameTo(retired)) error("retire_failed")
                if (!staging.renameTo(rootfsDir)) {
                    if (retired.exists()) retired.renameTo(rootfsDir)
                    error("install_failed")
                }
                File(rootfsDir, ".oc_pocket_rootfs").writeText(ROOTFS_VERSION)
                File(rootfsDir, "tmp").mkdirs()
                File(rootfsDir, "dev").mkdirs()
                File(rootfsDir, "proc").mkdirs()
                File(rootfsDir, "sys").mkdirs()
                try {
                    deleteRecursively(retired)
                } catch (_: Throwable) {
                }
                error = null
                phase = "stopped"
                message = "rootfs 已还原"
                restoring = false
                emitBackup(mapOf("stage" to "done", "done" to total, "total" to total))
                log("restoreRootfs: restored rootfs, entries=$count")
                done(null)
            } catch (t: Throwable) {
                log("restoreRootfs failed: ${t.javaClass.name}: ${t.message}")
                try {
                    deleteRecursively(staging)
                } catch (_: Throwable) {
                }
                if (!rootfsDir.exists() && retired.exists()) {
                    try {
                        retired.renameTo(rootfsDir)
                    } catch (_: Throwable) {
                    }
                }
                restoring = false
                val code = when (t) {
                    is RemoteStoreException -> t.code
                    else -> when (t.message) {
                        "missing_metadata", "unsupported_format", "missing_version", "missing_root", "missing_opencode", "open_failed", "local_not_found", "invalid" -> t.message
                        else -> "restore_failed"
                    }
                }
                emitBackup(mapOf("stage" to "failed", "done" to 0L, "total" to 0L))
                done(code)
            }
        }
    }

    private fun pidOf(p: Process?): Int {
        if (p == null) return -1
        return try {
            val f = p.javaClass.getDeclaredField("pid")
            f.isAccessible = true
            (f.get(p) as? Number)?.toInt() ?: -1
        } catch (_: Throwable) {
            -1
        }
    }

    fun exec(command: String) {
        if (!File(rootfsDir, ".oc_pocket_rootfs").exists()) {
            emitTerminal("0:line:容器尚未初始化，请先启动本机容器")
            emitTerminal("0:exit:1")
            return
        }
        terminalProcess?.destroy()
        val run = ++terminalRun
        Thread({
            try {
                val cmd = listOf(
                    prootFile.absolutePath,
                    "--kill-on-exit",
                    "--link2symlink",
                    "-0",
                    "-r", rootfsDir.absolutePath,
                    "-b", "/dev",
                    "-b", "/proc",
                    "-b", "/sys",
                    "-w", "/root",
                    "/usr/bin/env", "-i",
                    "HOME=/root",
                    "TERM=xterm-256color",
                    "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
                    "LANG=C.UTF-8",
                    "LC_ALL=C.UTF-8",
                    "/bin/bash", "-lc", command,
                )
                val pb = ProcessBuilder(cmd)
                pb.directory(baseDir)
                pb.redirectErrorStream(true)
                val env = pb.environment()
                env["PROOT_TMP_DIR"] = tmpDir.absolutePath
                env["PROOT_LOADER"] = loaderFile.absolutePath
                env["PROOT_NO_SECCOMP"] = "1"
                env["LD_LIBRARY_PATH"] = nativeLibDir.absolutePath
                emitTerminal("$run:start")
                val p = pb.start()
                terminalProcess = p
                p.inputStream.bufferedReader().useLines { lines ->
                    lines.forEach { line ->
                        if (terminalRun == run) emitTerminal("$run:line:$line")
                    }
                }
                val code = p.waitFor()
                if (terminalRun == run) terminalProcess = null
                if (terminalRun == run) emitTerminal("$run:exit:$code")
            } catch (t: Throwable) {
                if (terminalRun == run) {
                    terminalProcess = null
                    emitTerminal("$run:line:${t.javaClass.simpleName}: ${t.message}")
                    emitTerminal("$run:exit:1")
                }
            }
        }, "oc-terminal").start()
    }

    fun stopTerminal() {
        terminalRun++
        val p = terminalProcess
        terminalProcess = null
        try {
            p?.destroy()
            val pid = pidOf(p)
            if (pid > 0) {
                try {
                    Os.kill(pid, 9)
                } catch (_: Throwable) {
                }
            }
        } catch (_: Throwable) {
        }
        emitTerminal("${terminalRun}:exit:130")
    }

    private fun log(line: String) {
        val stamped = "${timeFormat.format(Date())} $line"
        synchronized(logLock) {
            logBuffer.addLast(stamped)
            while (logBuffer.size > MAX_LOG_LINES) logBuffer.removeFirst()
        }
        Log.i("OcPocket", line)
        emitLog("[runtime] $stamped")
    }

    private fun prepare() {
        baseDir.mkdirs()
        tmpDir.mkdirs()
        val marker = File(rootfsDir, ".oc_pocket_rootfs")
        if (marker.exists() && marker.readText().trim() == ROOTFS_VERSION) {
            startupProgress = 0.72
            log("prepare: rootfs 已就绪，跳过解压 (${rootfsDir.absolutePath})")
            return
        }
        startupProgress = 0.02
        log("prepare: 开始解压 Ubuntu rootfs（首次启动需要 1–3 分钟）")
        if (rootfsDir.exists()) {
            log("prepare: 清理旧 rootfs")
            deleteRecursively(rootfsDir)
        }
        rootfsDir.mkdirs()
        val archive = File(baseDir, "rootfs.tar.gz")
        val copyStart = System.currentTimeMillis()
        val copyTotal = try {
            context.assets.openFd(ASSET_PATH).use { it.length }
        } catch (_: Throwable) {
            0L
        }
        var copied = 0L
        context.assets.open(ASSET_PATH).use { input ->
            FileOutputStream(archive).use { output ->
                val buffer = ByteArray(1 shl 20)
                while (true) {
                    val read = input.read(buffer)
                    if (read <= 0) break
                    output.write(buffer, 0, read)
                    copied += read
                    if (copyTotal > 0) {
                        startupProgress = 0.02 + 0.14 * (copied.toDouble() / copyTotal).coerceIn(0.0, 1.0)
                    }
                }
            }
        }
        startupProgress = 0.18
        log("prepare: 已复制资源 ${archive.length() / 1024 / 1024} MB -> ${archive.absolutePath} (${System.currentTimeMillis() - copyStart} ms)")
        log("prepare: 开始解压 tar.gz")
        var count = 0
        var lastReport = 0L
        val extractStart = System.currentTimeMillis()
        val compressed = CountingInputStream(BufferedInputStream(FileInputStream(archive), 1 shl 20))
        val archiveBytes = archive.length().coerceAtLeast(1L)
        GzipCompressorInputStream(compressed).use { gz ->
            TarArchiveInputStream(gz).use { tar ->
                var entry: TarArchiveEntry? = tar.nextEntry
                val rootPath = rootfsDir.canonicalPath + File.separator
                while (entry != null) {
                    val name = entry.name.trimStart('/')
                    if (name.isNotEmpty()) {
                        val out = File(rootfsDir, name)
                        if (!out.canonicalPath.startsWith(rootPath) && out.canonicalPath != rootfsDir.canonicalPath) {
                            throw SecurityException("非法路径: ${entry.name}")
                        }
                        when {
                            entry.isDirectory -> out.mkdirs()
                            entry.isSymbolicLink -> {
                                out.parentFile?.mkdirs()
                                try {
                                    Files.deleteIfExists(out.toPath())
                                } catch (_: Throwable) {
                                }
                                Files.createSymbolicLink(out.toPath(), Paths.get(entry.linkName))
                            }
                            entry.isLink -> {
                                out.parentFile?.mkdirs()
                                val src = File(rootfsDir, entry.linkName.trimStart('/'))
                                try {
                                    if (src.exists()) Files.createLink(out.toPath(), src.toPath())
                                } catch (_: Throwable) {
                                    if (src.exists()) src.copyTo(out, overwrite = true)
                                }
                            }
                            entry.isFile -> {
                                out.parentFile?.mkdirs()
                                FileOutputStream(out).use { fos -> tar.copyTo(fos, 1 shl 18) }
                                applyMode(out, entry.mode)
                            }
                        }
                        count++
                        extractedCount = count
                        if ((count and 0x3F) == 0) {
                            val fraction = (compressed.count.toDouble() / archiveBytes).coerceIn(0.0, 1.0)
                            startupProgress = 0.18 + 0.50 * fraction
                        }
                        val now = System.currentTimeMillis()
                        if (now - lastReport > 4000) {
                            lastReport = now
                            phase = "extracting"
                            message = "正在解压 rootfs（已处理 $count 项）"
                            log("prepare: 已解压 $count 项, elapsed=${(now - extractStart) / 1000}s")
                        }
                    }
                    entry = tar.nextEntry
                }
            }
        }
        archive.delete()
        File(rootfsDir, "tmp").mkdirs()
        File(rootfsDir, "root").mkdirs()
        File(rootfsDir, "dev").mkdirs()
        File(rootfsDir, "proc").mkdirs()
        File(rootfsDir, "sys").mkdirs()
        marker.writeText(ROOTFS_VERSION)
        startupProgress = 0.70
        phase = "extracting"
        log("prepare: rootfs 解压完成, $count 项, 耗时 ${(System.currentTimeMillis() - extractStart) / 1000}s")
    }

    private fun applyMode(file: File, mode: Int) {
        try {
            val perms = HashSet<PosixFilePermission>()
            if (mode and 0b100000000 != 0) perms.add(PosixFilePermission.OWNER_READ)
            if (mode and 0b010000000 != 0) perms.add(PosixFilePermission.OWNER_WRITE)
            if (mode and 0b001000000 != 0) perms.add(PosixFilePermission.OWNER_EXECUTE)
            if (mode and 0b000100000 != 0) perms.add(PosixFilePermission.GROUP_READ)
            if (mode and 0b000010000 != 0) perms.add(PosixFilePermission.GROUP_WRITE)
            if (mode and 0b000001000 != 0) perms.add(PosixFilePermission.GROUP_EXECUTE)
            if (mode and 0b000000100 != 0) perms.add(PosixFilePermission.OTHERS_READ)
            if (mode and 0b000000010 != 0) perms.add(PosixFilePermission.OTHERS_WRITE)
            if (mode and 0b000000001 != 0) perms.add(PosixFilePermission.OTHERS_EXECUTE)
            if (perms.isNotEmpty()) Files.setPosixFilePermissions(file.toPath(), perms)
        } catch (_: Throwable) {
        }
    }

    private fun deleteRecursively(file: File) {
        if (Files.isSymbolicLink(file.toPath())) {
            Files.deleteIfExists(file.toPath())
            return
        }
        if (file.isDirectory) {
            file.listFiles()?.forEach { deleteRecursively(it) }
        }
        file.delete()
    }

    private fun launch() {
        if (stopping) {
            log("launch: aborted because stopping=true")
            return
        }
        startupProgress = 0.78
        phase = "starting"
        message = "正在启动 OpenCode 服务"
        val rootfs = rootfsDir.absolutePath
        val cmd = listOf(
            prootFile.absolutePath,
            "--kill-on-exit",
            "--link2symlink",
            "-0",
            "-r", rootfs,
            "-b", "/dev",
            "-b", "/proc",
            "-b", "/sys",
            "-w", "/root",
            "/usr/bin/env", "-i",
            "HOME=/root",
            "TERM=xterm-256color",
            "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
            "LANG=C.UTF-8",
            "LC_ALL=C.UTF-8",
            "/usr/local/bin/opencode", "serve", "--hostname", "127.0.0.1", "--port", PORT.toString(),
        )
        log("launch: cmd=${cmd.joinToString(" ")}")
        val pb = ProcessBuilder(cmd)
        pb.directory(baseDir)
        pb.redirectErrorStream(true)
        val env = pb.environment()
        env["PROOT_TMP_DIR"] = tmpDir.absolutePath
        env["PROOT_LOADER"] = loaderFile.absolutePath
        env["PROOT_NO_SECCOMP"] = "1"
        env["LD_LIBRARY_PATH"] = nativeLibDir.absolutePath
        log("launch: env PROOT_TMP_DIR=${tmpDir.absolutePath} PROOT_LOADER=${loaderFile.absolutePath} LD_LIBRARY_PATH=${nativeLibDir.absolutePath}")
        val launchStart = System.currentTimeMillis()
        val p = pb.start()
        process = p
        log("launch: process started pid=${pidOf(p)} (${System.currentTimeMillis() - launchStart} ms)")
        Thread({
            try {
                p.inputStream.bufferedReader().useLines { lines ->
                    lines.forEach { line ->
                        log("opencode> $line")
                    }
                }
                log("opencode stdout closed")
            } catch (t: Throwable) {
                log("opencode stdout reader error: ${t.message}")
            }
        }, "oc-runtime-log").start()
        Thread({
            val deadline = System.currentTimeMillis() + 180_000
            var healthy = false
            while (!stopping && System.currentTimeMillis() < deadline) {
                if (!p.isAlive) {
                    log("health: process exited during startup")
                    break
                }
                healthChecks++
                startupProgress = (0.78 + 0.14 * (1 - exp(-healthChecks / 5.0))).coerceAtMost(0.95)
                val checkStart = System.currentTimeMillis()
                val ok = checkHealth()
                val elapsed = System.currentTimeMillis() - checkStart
                if (healthChecks == 1 || healthChecks % 5 == 0 || ok) {
                    log("health: attempt=$healthChecks ok=$ok elapsed=${elapsed}ms lastError=$lastHealthError")
                }
                if (ok) {
                    healthy = true
                    break
                }
                try {
                    Thread.sleep(700)
                } catch (_: InterruptedException) {
                    break
                }
            }
            if (stopping) {
                log("health: stopped by user")
                return@Thread
            }
            if (healthy) {
                startupProgress = 1.0
                phase = "ready"
                message = "OpenCode 已就绪"
                error = null
                log("health: 健康检查通过，OpenCode 已就绪, checks=$healthChecks, total=${(System.currentTimeMillis() - launchStart) / 1000}s")
                OcKeepAliveService.start(context)
            } else if (p.isAlive) {
                OcKeepAliveService.stop(context)
                phase = "failed"
                message = "服务启动超时"
                error = "OpenCode 服务在 180 秒内未就绪 (checks=$healthChecks, lastError=$lastHealthError)"
                log("health: TIMEOUT $error")
                OcKeepAliveService.stop(context)
            } else {
                val code = try {
                    p.exitValue()
                } catch (_: Throwable) {
                    -1
                }
                phase = "failed"
                message = "OpenCode 进程已退出"
                error = "OpenCode 进程退出 (code=$code)，请查看日志"
                log("health: process exited code=$code")
                OcKeepAliveService.stop(context)
            }
        }, "oc-runtime-health").start()
    }

    private fun checkHealth(): Boolean {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL("http://127.0.0.1:$PORT/global/health").openConnection() as HttpURLConnection).apply {
                connectTimeout = 500
                readTimeout = 1500
                requestMethod = "GET"
            }
            val code = conn.responseCode
            if (code == 200) {
                val body = conn.inputStream.bufferedReader().readText()
                lastHealthError = ""
                body.contains("\"healthy\":true")
            } else {
                lastHealthError = "HTTP $code"
                false
            }
        } catch (t: Throwable) {
            lastHealthError = "${t.javaClass.simpleName}: ${t.message}"
            false
        } finally {
            conn?.disconnect()
        }
    }

private class CountingInputStream(input: InputStream) : FilterInputStream(input) {
    var count = 0L
        private set

    override fun read(): Int {
        val value = super.read()
        if (value >= 0) count++
        return value
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        val read = super.read(b, off, len)
        if (read > 0) count += read
        return read
    }
}
}
