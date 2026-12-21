package com.vmtst.oc_pocket

import android.content.Context
import android.system.Os
import android.util.Log
import java.io.File
import java.util.concurrent.Executors

/** Interactive PTY-backed bash shell inside the local Ubuntu rootfs. */
class LocalPty(
    private val context: Context,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    private val baseDir = File(context.filesDir, "runtime")
    private val rootfsDir = File(baseDir, "rootfs")
    private val tmpDir = File(baseDir, "tmp")
    private val nativeLibDir: File get() = File(context.applicationInfo.nativeLibraryDir)
    private val prootFile: File get() = File(nativeLibDir, "libproot.so")
    private val loaderFile: File get() = File(nativeLibDir, "libproot_loader.so")

    private val lock = Any()
    private val writer = Executors.newSingleThreadExecutor { r -> Thread(r, "oc-pty-writer").apply { isDaemon = true } }
    @Volatile private var process: Process? = null
    @Volatile private var generation = 0

    fun start(cols: Int, rows: Int, cwd: String): Boolean {
        val marker = File(rootfsDir, ".oc_pocket_rootfs")
        if (!marker.exists() || !prootFile.exists() || !loaderFile.exists()) {
            emit(mapOf("type" to "error", "message" to "本机容器尚未就绪"))
            return false
        }
        val c = cols.coerceIn(20, 400)
        val r = rows.coerceIn(5, 200)
        val workdir = cwd.takeIf { it.startsWith("/") } ?: "/root"
        synchronized(lock) {
            stopInternal()
            val run = ++generation
            try {
                val tmp = File(rootfsDir, "tmp").apply { mkdirs() }
                val shell = File(tmp, ".oc_pty_shell.sh")
                shell.writeText(
                    """
                    |#!/bin/bash
                    |(
                    |  while :; do
                    |    if [ -r /tmp/.oc_pty_size ]; then
                    |      read -r __c __r < /tmp/.oc_pty_size
                    |      if [ -n "${'$'}__c" ] && [ -n "${'$'}__r" ]; then
                    |        stty rows "${'$'}__r" cols "${'$'}__c" 2>/dev/null
                    |      fi
                    |    fi
                    |    sleep 0.4
                    |  done
                    |) >/dev/null 2>&1 &
                    |exec /bin/bash -i
                    |""".trimMargin()
                )
                writeSize(c, r)
                val cmd = listOf(
                    prootFile.absolutePath,
                    "--kill-on-exit",
                    "--link2symlink",
                    "-0",
                    "-r", rootfsDir.absolutePath,
                    "-b", "/dev",
                    "-b", "/proc",
                    "-b", "/sys",
                    "-w", workdir,
                    "/usr/bin/env", "-i",
                    "HOME=/root",
                    "TERM=xterm-256color",
                    "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
                    "LANG=C.UTF-8",
                    "LC_ALL=C.UTF-8",
                    "COLUMNS=$c",
                    "LINES=$r",
                    "/usr/bin/script", "-q", "-e", "-f",
                    "-c", "/bin/bash /tmp/.oc_pty_shell.sh",
                    "/dev/null",
                )
                val pb = ProcessBuilder(cmd)
                pb.directory(baseDir)
                pb.redirectErrorStream(true)
                val env = pb.environment()
                env["PROOT_TMP_DIR"] = tmpDir.absolutePath
                env["PROOT_LOADER"] = loaderFile.absolutePath
                env["PROOT_NO_SECCOMP"] = "1"
                env["LD_LIBRARY_PATH"] = nativeLibDir.absolutePath
                val p = pb.start()
                process = p
                Log.i("OcPocket", "pty: started pid=${pidOf(p)} ${c}x$r cwd=$workdir")
                emit(mapOf("type" to "started", "cols" to c, "rows" to r))
                Thread({ readLoop(p, run) }, "oc-pty-reader").start()
                return true
            } catch (t: Throwable) {
                process = null
                Log.w("OcPocket", "pty: start failed ${t.javaClass.simpleName}: ${t.message}")
                emit(mapOf("type" to "error", "message" to "终端启动失败: ${t.message ?: t.javaClass.simpleName}"))
                return false
            }
        }
    }

    fun write(data: String): Boolean {
        val p = process ?: return false
        if (data.isEmpty()) return true
        writer.execute {
            try {
                p.outputStream.write(data.toByteArray(Charsets.UTF_8))
                p.outputStream.flush()
            } catch (_: Throwable) {
            }
        }
        return true
    }

    fun resize(cols: Int, rows: Int): Boolean {
        if (process == null) return false
        writeSize(cols.coerceIn(20, 400), rows.coerceIn(5, 200))
        return true
    }

    fun stop(): Boolean {
        synchronized(lock) {
            generation++
            stopInternal()
        }
        return true
    }

    private fun writeSize(cols: Int, rows: Int) {
        try {
            val tmp = File(rootfsDir, "tmp").apply { mkdirs() }
            val target = File(tmp, ".oc_pty_size")
            val staging = File(tmp, ".oc_pty_size.tmp")
            staging.writeText("$cols $rows\n")
            if (!staging.renameTo(target)) {
                target.writeText("$cols $rows\n")
                staging.delete()
            }
        } catch (_: Throwable) {
        }
    }

    private fun readLoop(p: Process, run: Int) {
        try {
            val buf = ByteArray(4096)
            while (true) {
                val n = p.inputStream.read(buf)
                if (n < 0) break
                if (n == 0 || run != generation) continue
                emit(mapOf("type" to "output", "data" to buf.copyOf(n)))
            }
        } catch (t: Throwable) {
            if (run == generation) Log.i("OcPocket", "pty: output ended ${t.message}")
            if (run == generation) emit(mapOf("type" to "output", "data" to "\r\n[终端输出已断开]\r\n".toByteArray(Charsets.UTF_8)))
        } finally {
            val code = try {
                p.waitFor()
            } catch (_: Throwable) {
                -1
            }
            synchronized(lock) {
                if (process === p) process = null
            }
            if (run == generation) {
                Log.i("OcPocket", "pty: exited code=$code")
                emit(mapOf("type" to "exit", "code" to code))
            }
        }
    }

    private fun stopInternal() {
        val p = process
        process = null
        if (p == null) return
        try {
            p.outputStream.close()
        } catch (_: Throwable) {
        }
        try {
            p.destroy()
        } catch (_: Throwable) {
        }
        val pid = pidOf(p)
        if (pid > 0) {
            try {
                Os.kill(pid, 9)
            } catch (_: Throwable) {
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
}
