package com.vmtst.oc_pocket

import java.io.BufferedReader
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.InputStreamReader
import java.io.OutputStream
import java.io.OutputStreamWriter
import java.io.PrintWriter
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Collections
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap

class BackupFtpServer(private val rootDir: File) {
    val username: String = "andoc"
    val token: String = newToken()

    @Volatile private var running = false
    private var serverSocket: ServerSocket? = null
    private var acceptThread: Thread? = null
    private val sessions = ConcurrentHashMap.newKeySet<Session>()

    var port: Int = 0
        private set

    private val root: File
        get() = rootDir.apply { mkdirs() }

    fun start(): Int {
        if (running) return port
        val dir = root
        var lastError: Throwable? = null
        for (attempt in 0 until 32) {
            val candidate = try {
                ServerSocket().apply {
                    reuseAddress = true
                    bind(InetSocketAddress(0))
                }
            } catch (t: Throwable) {
                lastError = t
                continue
            }
            if (candidate.localPort >= 50000) {
                serverSocket = candidate
                port = candidate.localPort
                running = true
                acceptThread = Thread({ acceptLoop(candidate, dir) }, "andoc-ftp-accept").apply {
                    isDaemon = true
                    start()
                }
                return port
            }
            try {
                candidate.close()
            } catch (_: Throwable) {
            }
        }
        throw IOException(lastError?.message ?: "无法分配 50000 以上端口")
    }

    fun stop() {
        running = false
        try {
            serverSocket?.close()
        } catch (_: Throwable) {
        }
        serverSocket = null
        for (session in sessions.toList()) {
            try {
                session.close()
            } catch (_: Throwable) {
            }
        }
        sessions.clear()
        acceptThread?.interrupt()
        acceptThread = null
    }

    private fun acceptLoop(server: ServerSocket, dir: File) {
        while (running) {
            val socket = try {
                server.accept()
            } catch (_: Throwable) {
                if (!running) break
                continue
            }
            if (!running) {
                try {
                    socket.close()
                } catch (_: Throwable) {
                }
                break
            }
            val session = Session(socket, dir)
            sessions.add(session)
            Thread({
                try {
                    session.run()
                } catch (_: Throwable) {
                } finally {
                    sessions.remove(session)
                    session.close()
                }
            }, "andoc-ftp-session").apply {
                isDaemon = true
                start()
            }
        }
    }

    private inner class Session(private val socket: Socket, private val root: File) {
        private val reader = BufferedReader(InputStreamReader(socket.getInputStream(), Charsets.UTF_8))
        private val writer = PrintWriter(OutputStreamWriter(socket.getOutputStream(), Charsets.UTF_8), false)
        private val rootCanonical: String = root.canonicalPath
        private val rootPrefix: String = rootCanonical.trimEnd(File.separatorChar) + File.separatorChar
        private var sessionDir = "/"
        private var userOk = false
        private var loggedIn = false
        private var dataServer: ServerSocket? = null

        fun close() {
            closeData()
            try {
                socket.close()
            } catch (_: Throwable) {
            }
        }

        fun run() {
            reply(220, "AndOC backup server ready")
            while (running) {
                val line = try {
                    reader.readLine()
                } catch (_: Throwable) {
                    null
                } ?: break
                val command = line.substringBefore(' ').trim().uppercase(Locale.US)
                val arg = line.substringAfter(' ', "").trim()
                if (command == "QUIT") {
                    reply(221, "Bye")
                    break
                }
                try {
                    handle(command, arg)
                } catch (_: Throwable) {
                    try {
                        reply(451, "Request failed")
                    } catch (_: Throwable) {
                    }
                }
            }
        }

        private fun handle(command: String, arg: String) {
            when (command) {
                "USER" -> {
                    loggedIn = false
                    userOk = arg == username
                    if (userOk) reply(331, "Password required") else reply(530, "Invalid user")
                    return
                }
                "PASS" -> {
                    if (userOk && arg == token) {
                        loggedIn = true
                        reply(230, "Login successful")
                    } else {
                        reply(530, "Login incorrect")
                    }
                    return
                }
                "SYST" -> {
                    reply(215, "UNIX Type: L8")
                    return
                }
                "FEAT" -> {
                    writer.print("211-Features:\r\n UTF8\r\n SIZE\r\n MDTM\r\n EPSV\r\n PASV\r\n211 End\r\n")
                    writer.flush()
                    return
                }
                "OPTS", "NOOP", "CLNT" -> {
                    reply(200, "OK")
                    return
                }
                "TYPE", "MODE", "STRU" -> {
                    reply(200, "OK")
                    return
                }
            }
            if (!loggedIn) {
                reply(530, "Please login")
                return
            }
            when (command) {
                "PWD", "XPWD" -> reply(257, "\"$sessionDir\" is current directory")
                "CWD", "XCWD" -> changeDirectory(arg)
                "PASV" -> enterPassive(false)
                "EPSV" -> enterPassive(true)
                "LIST" -> list(arg)
                "MLSD" -> mlsd(arg)
                "SIZE" -> size(arg)
                "MDTM" -> mdtm(arg)
                "RETR" -> retrieve(arg)
                "STOR" -> store(arg)
                "DELE" -> delete(arg)
                "MKD", "XMKD" -> makeDirectory(arg)
                "RMD", "XRMD" -> removeDirectory(arg)
                "ABOR" -> {
                    closeData()
                    reply(226, "Abort successful")
                }
                else -> reply(502, "Command not implemented")
            }
        }

        private fun reply(code: Int, message: String) {
            writer.print("$code $message\r\n")
            writer.flush()
        }

        private fun closeData() {
            try {
                dataServer?.close()
            } catch (_: Throwable) {
            }
            dataServer = null
        }

        private fun normalizeVirtual(raw: String): String? {
            val value = raw.trim()
            if (value.isEmpty()) return null
            val absolute = if (value.startsWith("/")) value else "$sessionDir/$value"
            val parts = ArrayList<String>()
            for (segment in absolute.split('/')) {
                when (segment) {
                    "", "." -> {
                    }
                    ".." -> {
                        if (parts.isNotEmpty()) parts.removeAt(parts.lastIndex)
                    }
                    else -> parts.add(segment)
                }
            }
            val normalized = "/" + parts.joinToString("/")
            return if (normalized == "/" ||
                normalized == BackupPaths.REMOTE_PATH ||
                normalized.startsWith("${BackupPaths.REMOTE_PATH}/")
            ) normalized else null
        }

        private fun fileFor(logical: String): File? {
            val file = when {
                logical == "/" || logical == BackupPaths.REMOTE_PATH -> root
                logical.startsWith("${BackupPaths.REMOTE_PATH}/") ->
                    File(root, logical.removePrefix("${BackupPaths.REMOTE_PATH}/"))
                else -> return null
            }
            return try {
                val canonical = file.canonicalFile
                if (canonical.path == rootCanonical || canonical.path.startsWith(rootPrefix)) canonical else null
            } catch (_: Throwable) {
                null
            }
        }

        private fun resolve(arg: String): Pair<String, File>? {
            val logical = normalizeVirtual(arg) ?: return null
            val file = fileFor(logical) ?: return null
            return logical to file
        }

        private fun changeDirectory(arg: String) {
            val resolved = resolve(arg)
            if (resolved == null || !resolved.second.isDirectory) {
                reply(550, "Directory not found")
                return
            }
            sessionDir = resolved.first
            reply(250, "Directory changed")
        }

        private fun enterPassive(extended: Boolean) {
            try {
                closeData()
                val data = ServerSocket().apply {
                    reuseAddress = true
                    soTimeout = 15_000
                    bind(InetSocketAddress(socket.localAddress, 0))
                }
                dataServer = data
                val localPort = data.localPort
                if (extended) {
                    reply(229, "Entering Extended Passive Mode (|||$localPort|)")
                } else {
                    val address = (socket.localAddress as? Inet4Address)?.hostAddress ?: "127.0.0.1"
                    val octets = address.split('.').mapNotNull { it.toIntOrNull() }.takeIf { it.size == 4 }
                    if (octets == null) {
                        closeData()
                        reply(425, "Cannot open passive connection")
                        return
                    }
                    val p1 = localPort / 256
                    val p2 = localPort % 256
                    reply(227, "Entering Passive Mode (${octets[0]},${octets[1]},${octets[2]},${octets[3]},$p1,$p2)")
                }
            } catch (_: Throwable) {
                closeData()
                reply(425, "Cannot open passive connection")
            }
        }

        private fun takeDataServer(): ServerSocket? {
            val data = dataServer
            dataServer = null
            return data
        }

        private fun sendData(write: (OutputStream) -> Unit) {
            val data = takeDataServer()
            if (data == null) {
                reply(425, "Use PASV or EPSV first")
                return
            }
            var accepted: Socket? = null
            try {
                reply(150, "Opening data connection")
                accepted = data.accept()
                try {
                    data.close()
                } catch (_: Throwable) {
                }
                val output = accepted.getOutputStream()
                write(output)
                output.flush()
                accepted.close()
                accepted = null
                reply(226, "Transfer complete")
            } catch (_: Throwable) {
                try {
                    accepted?.close()
                } catch (_: Throwable) {
                }
                try {
                    data.close()
                } catch (_: Throwable) {
                }
                reply(426, "Transfer aborted")
            }
        }

        private fun sendSpeedTest() {
            sendData { output ->
                val buffer = ByteArray(64 * 1024)
                var remaining = BackupPaths.SPEEDTEST_SIZE
                while (remaining > 0) {
                    val chunk = minOf(buffer.size, remaining)
                    output.write(buffer, 0, chunk)
                    remaining -= chunk
                }
            }
        }

        private fun list(arg: String) {
            val raw = if (arg.startsWith("-")) "" else arg
            val resolved = if (raw.isEmpty()) resolve(sessionDir) else resolve(raw)
            if (resolved == null) {
                reply(550, "No such file or directory")
                return
            }
            val target = resolved.second
            val files = when {
                target.isDirectory -> target.listFiles()?.sortedBy { it.name } ?: emptyList()
                target.isFile -> listOf(target)
                else -> emptyList()
            }.filter { it.name != BackupPaths.SPEEDTEST_NAME && !it.name.endsWith(".part") }
            if (files.isEmpty() && !target.isDirectory && !target.isFile) {
                reply(550, "No such file or directory")
                return
            }
            val format = SimpleDateFormat("MMM dd HH:mm", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            val lines = files.joinToString("") { file ->
                val kind = if (file.isDirectory) "drwxr-xr-x" else "-rw-r--r--"
                val modified = format.format(Date(file.lastModified()))
                "$kind 1 owner group ${file.length()} $modified ${file.name}\r\n"
            }
            sendData { output -> output.write(lines.toByteArray(Charsets.UTF_8)) }
        }

        private fun mlsd(arg: String) {
            val resolved = if (arg.isEmpty()) resolve(sessionDir) else resolve(arg)
            if (resolved == null) {
                reply(550, "No such directory")
                return
            }
            val target = resolved.second
            val files = if (target.isDirectory) target.listFiles()?.sortedBy { it.name } ?: emptyList() else listOf(target)
            val format = SimpleDateFormat("yyyyMMddHHmmss", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            val lines = files.asSequence()
                .filter { it.name != BackupPaths.SPEEDTEST_NAME && !it.name.endsWith(".part") }
                .joinToString("") { file ->
                    val type = if (file.isDirectory) "dir" else "file"
                    val modify = format.format(Date(file.lastModified()))
                    "type=$type;size=${file.length()};modify=$modify; ${file.name}\r\n"
                }
            sendData { output -> output.write(lines.toByteArray(Charsets.UTF_8)) }
        }

        private fun size(arg: String) {
            if (arg.substringAfterLast('/') == BackupPaths.SPEEDTEST_NAME) {
                reply(213, "${BackupPaths.SPEEDTEST_SIZE}")
                return
            }
            val file = resolve(arg)?.second
            if (file == null || !file.isFile) {
                reply(550, "File not found")
                return
            }
            reply(213, "${file.length()}")
        }

        private fun mdtm(arg: String) {
            val file = resolve(arg)?.second
            if (file == null || !file.isFile) {
                reply(550, "File not found")
                return
            }
            val format = SimpleDateFormat("yyyyMMddHHmmss", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            reply(213, format.format(Date(file.lastModified())))
        }

        private fun retrieve(arg: String) {
            if (arg.substringAfterLast('/') == BackupPaths.SPEEDTEST_NAME) {
                sendSpeedTest()
                return
            }
            val file = resolve(arg)?.second
            if (file == null || !file.isFile) {
                reply(550, "File not found")
                return
            }
            sendData { output ->
                FileInputStream(file).use { input -> input.copyTo(output, 1 shl 18) }
            }
        }

        private fun store(arg: String) {
            val logical = normalizeVirtual(arg)
            val target = logical?.let { fileFor(it) }
            if (logical == null || target == null || target.path == rootCanonical || target == root) {
                reply(550, "Invalid path")
                return
            }
            val parent = target.parentFile
            if (parent == null || (!parent.exists() && !parent.mkdirs())) {
                reply(550, "Cannot create directory")
                return
            }
            val data = takeDataServer()
            if (data == null) {
                reply(425, "Use PASV or EPSV first")
                return
            }
            val temp = File(parent, "${target.name}.part")
            var accepted: Socket? = null
            try {
                reply(150, "Opening data connection")
                accepted = data.accept()
                try {
                    data.close()
                } catch (_: Throwable) {
                }
                FileOutputStream(temp).use { output ->
                    accepted.getInputStream().use { input -> input.copyTo(output, 1 shl 18) }
                }
                accepted.close()
                accepted = null
                if (target.exists() && !target.delete()) throw IOException("Cannot replace target")
                if (!temp.renameTo(target)) throw IOException("Cannot finalize upload")
                reply(226, "Transfer complete")
            } catch (_: Throwable) {
                try {
                    accepted?.close()
                } catch (_: Throwable) {
                }
                try {
                    data.close()
                } catch (_: Throwable) {
                }
                try {
                    temp.delete()
                } catch (_: Throwable) {
                }
                reply(426, "Transfer aborted")
            }
        }

        private fun delete(arg: String) {
            val file = resolve(arg)?.second
            if (file == null || !file.isFile || !file.delete()) {
                reply(550, "Delete failed")
                return
            }
            reply(250, "File deleted")
        }

        private fun makeDirectory(arg: String) {
            val logical = normalizeVirtual(arg)
            val dir = logical?.let { fileFor(it) }
            if (logical == null || dir == null || (dir.exists() && !dir.isDirectory) || (!dir.exists() && !dir.mkdirs())) {
                reply(550, "Create directory failed")
                return
            }
            reply(257, "\"$logical\" created")
        }

        private fun removeDirectory(arg: String) {
            val logical = normalizeVirtual(arg)
            val dir = logical?.let { fileFor(it) }
            if (logical == null || dir == null || dir == root || !dir.isDirectory || !dir.delete()) {
                reply(550, "Remove directory failed")
                return
            }
            reply(250, "Directory removed")
        }
    }

    companion object {
        fun endpoints(port: Int): List<String> {
            val result = LinkedHashSet<String>()
            try {
                for (network in Collections.list(NetworkInterface.getNetworkInterfaces())) {
                    if (!network.isUp || network.isLoopback) continue
                    for (address in Collections.list(network.inetAddresses)) {
                        if (address is Inet4Address &&
                            !address.isLoopbackAddress &&
                            !address.isLinkLocalAddress &&
                            !address.isAnyLocalAddress
                        ) {
                            val host = address.hostAddress ?: continue
                            result.add("$host:$port")
                        }
                    }
                }
            } catch (_: Throwable) {
            }
            return result.toList()
        }

        private fun newToken(): String {
            val bytes = ByteArray(8)
            SecureRandom().nextBytes(bytes)
            return bytes.joinToString("") { "%02x".format(it) }
        }
    }
}
