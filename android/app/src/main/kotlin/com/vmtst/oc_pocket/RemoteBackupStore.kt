package com.vmtst.oc_pocket

import android.content.Context
import android.util.Base64
import android.util.Xml
import org.apache.commons.net.ftp.FTP
import org.apache.commons.net.ftp.FTPClient
import org.apache.commons.net.ftp.FTPSClient
import org.xmlpull.v1.XmlPullParser
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.net.URLEncoder
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.text.SimpleDateFormat
import java.time.Duration
import java.util.Locale
import java.util.TimeZone
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

class RemoteStoreException(val code: String, val detail: String? = null) : Exception(detail ?: code)

object BackupPaths {
    const val DIR_NAME = "oc-pocket-backups"
    const val REMOTE_PATH = "/oc-pocket-backups"
    const val SPEEDTEST_NAME = ".andoc-speedtest"
    const val SPEEDTEST_SIZE = 1024 * 1024

    fun localDir(context: Context): File {
        val base = context.getExternalFilesDir(null) ?: context.filesDir
        return File(base, DIR_NAME).apply { mkdirs() }
    }

    fun list(context: Context): List<RemoteBackupFile> {
        val dir = localDir(context)
        val files = dir.listFiles() ?: return emptyList()
        return files.asSequence()
            .filter { it.isFile && it.name.lowercase(Locale.US).endsWith(".img") }
            .map { RemoteBackupFile(it.name, it.length().coerceAtLeast(0L), it.lastModified()) }
            .sortedWith(compareByDescending<RemoteBackupFile> { it.modified }.thenByDescending { it.name })
            .toList()
    }
}

data class RemoteBackupConfig(
    val protocol: String,
    val host: String,
    val port: Int,
    val path: String,
    val username: String,
    val password: String,
    val insecure: Boolean,
) {
    val normalizedPath: String get() = path.trim().trim('/')

    companion object {
        fun fromMap(raw: Any?): RemoteBackupConfig {
            val map = raw as? Map<*, *> ?: throw RemoteStoreException("remote_config", "Missing remote storage configuration")
            val protocol = map["protocol"]?.toString()?.trim()?.lowercase(Locale.US) ?: "ftp"
            if (protocol != "ftp" && protocol != "ftps" && protocol != "webdav") {
                throw RemoteStoreException("remote_config", "Unsupported protocol: $protocol")
            }
            val defaultPort = if (protocol == "webdav") 443 else 21
            val port = (map["port"] as? Number)?.toInt()
                ?: map["port"]?.toString()?.trim()?.toIntOrNull()
                ?: defaultPort
            val host = map["host"]?.toString()?.trim()?.trimEnd('/') ?: ""
            val path = BackupPaths.REMOTE_PATH
            if (host.isEmpty()) throw RemoteStoreException("remote_config", "Missing server address")
            if (port !in 1..65535) throw RemoteStoreException("remote_config", "Invalid port")
            return RemoteBackupConfig(
                protocol = protocol,
                host = host,
                port = port,
                path = path,
                username = map["username"]?.toString() ?: "",
                password = map["password"]?.toString() ?: "",
                insecure = map["insecure"] == true || map["insecure"]?.toString() == "true",
            )
        }
    }
}

data class RemoteBackupFile(
    val name: String,
    val size: Long,
    val modified: Long,
) {
    fun toMap(): Map<String, Any> = mapOf(
        "name" to name,
        "size" to size,
        "modified" to modified,
    )
}

object RemoteBackupStore {
    fun upload(config: RemoteBackupConfig, name: String, write: (OutputStream) -> Unit) {
        validateName(name)
        when (config.protocol) {
            "ftp", "ftps" -> uploadFtp(config, name, write)
            "webdav" -> uploadHttp(config, name, write)
            else -> throw RemoteStoreException("remote_config", "Unsupported protocol: ${config.protocol}")
        }
    }

    fun download(config: RemoteBackupConfig, name: String, read: (InputStream, Long) -> Unit) {
        validateName(name)
        when (config.protocol) {
            "ftp", "ftps" -> downloadFtp(config, name, read)
            "webdav" -> downloadHttp(config, name, read)
            else -> throw RemoteStoreException("remote_config", "Unsupported protocol: ${config.protocol}")
        }
    }

    fun list(config: RemoteBackupConfig): List<RemoteBackupFile> {
        return when (config.protocol) {
            "ftp", "ftps" -> listFtp(config)
            "webdav" -> listHttp(config)
            else -> throw RemoteStoreException("remote_config", "Unsupported protocol: ${config.protocol}")
        }
    }

    private fun validateName(name: String) {
        if (name.isBlank() || name == "." || name == ".." || name.contains('/') || name.contains('\\')) {
            throw RemoteStoreException("remote_config", "Invalid remote file name")
        }
    }

    private fun defaultPort(protocol: String): Int = if (protocol == "webdav") 443 else 21

    private fun uploadFtp(config: RemoteBackupConfig, name: String, write: (OutputStream) -> Unit) {
        withFtp(config) { client ->
            enterFtpDir(client, config.normalizedPath)
            val stream = client.storeFileStream(name)
                ?: throw RemoteStoreException("remote_failed", "FTP STOR ${client.replyCode} ${client.replyString}")
            var complete = false
            try {
                stream.use { write(it) }
                if (!client.completePendingCommand()) {
                    throw RemoteStoreException("remote_failed", "FTP STOR complete ${client.replyCode} ${client.replyString}")
                }
                complete = true
            } finally {
                if (!complete) {
                    try {
                        client.completePendingCommand()
                    } catch (_: Throwable) {
                    }
                    try {
                        client.deleteFile(name)
                    } catch (_: Throwable) {
                    }
                }
            }
        }
    }

    private fun downloadFtp(config: RemoteBackupConfig, name: String, read: (InputStream, Long) -> Unit) {
        withFtp(config) { client ->
            enterFtpDir(client, config.normalizedPath)
            val size = try {
                client.listFiles(name).firstOrNull { it.name == name }?.size ?: 0L
            } catch (_: Throwable) {
                0L
            }
            val stream = client.retrieveFileStream(name)
                ?: throw RemoteStoreException(
                    if (client.replyCode == 550) "remote_not_found" else "remote_failed",
                    "FTP RETR ${client.replyCode} ${client.replyString}",
                )
            var complete = false
            try {
                stream.use { read(it, size.coerceAtLeast(0L)) }
                if (!client.completePendingCommand()) {
                    throw RemoteStoreException("remote_failed", "FTP RETR complete ${client.replyCode} ${client.replyString}")
                }
                complete = true
            } finally {
                if (!complete) {
                    try {
                        client.completePendingCommand()
                    } catch (_: Throwable) {
                    }
                }
            }
        }
    }

    private fun listFtp(config: RemoteBackupConfig): List<RemoteBackupFile> {
        return withFtp(config) { client ->
            enterFtpDir(client, config.normalizedPath)
            val files = client.listFiles() ?: throw RemoteStoreException("remote_failed", "FTP LIST failed")
            files.asSequence()
                .filter { it.isFile && it.name.lowercase(Locale.US).endsWith(".img") }
                .map {
                    RemoteBackupFile(
                        name = it.name,
                        size = it.size.coerceAtLeast(0L),
                        modified = try {
                            it.timestamp?.timeInMillis ?: 0L
                        } catch (_: Throwable) {
                            0L
                        },
                    )
                }
                .sortedWith(compareByDescending<RemoteBackupFile> { it.modified }.thenByDescending { it.name })
                .toList()
        }
    }

    private fun <T> withFtp(config: RemoteBackupConfig, block: (FTPClient) -> T): T {
        val endpoint = parseFtpEndpoint(config)
        val implicit = config.protocol == "ftps" && endpoint.second == 990
        val client: FTPClient = if (config.protocol == "ftps") {
            val ftps = FTPSClient(implicit, if (config.insecure) trustAllContext() else SSLContext.getDefault())
            if (config.insecure) {
                ftps.setHostnameVerifier(HostnameVerifier { _, _ -> true })
            }
            ftps
        } else {
            FTPClient()
        }
        client.connectTimeout = 15_000
        client.defaultTimeout = 60_000
        try {
            client.setDataTimeout(Duration.ofSeconds(120))
        } catch (_: Throwable) {
        }
        try {
            client.connect(endpoint.first, endpoint.second)
            if (!client.login(config.username.ifBlank { "anonymous" }, if (config.username.isBlank()) "anonymous@" else config.password)) {
                throw RemoteStoreException("remote_auth", "FTP login ${client.replyCode} ${client.replyString}")
            }
            if (client is FTPSClient) {
                client.execPBSZ(0)
                client.execPROT("P")
            }
            client.enterLocalPassiveMode()
            if (!client.setFileType(FTP.BINARY_FILE_TYPE)) {
                throw RemoteStoreException("remote_failed", "FTP TYPE I ${client.replyCode} ${client.replyString}")
            }
            return block(client)
        } catch (e: RemoteStoreException) {
            throw e
        } catch (e: Throwable) {
            throw RemoteStoreException("remote_failed", "${e.javaClass.simpleName}: ${e.message ?: "FTP failed"}")
        } finally {
            try {
                if (client.isConnected) client.logout()
            } catch (_: Throwable) {
            }
            try {
                if (client.isConnected) client.disconnect()
            } catch (_: Throwable) {
            }
        }
    }

    fun selectFastestEndpoint(endpoints: List<String>, username: String, password: String): Map<String, Any> {
        val candidates = endpoints.mapNotNull { parseEndpoint(it) }.distinct()
        if (candidates.isEmpty()) {
            throw RemoteStoreException("no_endpoint", "No receive endpoint was provided")
        }
        val reachable = ArrayList<Pair<String, Int>>()
        for (endpoint in candidates) {
            if (probeEndpoint(endpoint.first, endpoint.second)) reachable.add(endpoint)
        }
        if (reachable.isEmpty()) {
            throw RemoteStoreException("remote_unreachable", "No reachable receive endpoint")
        }
        if (reachable.size == 1) {
            val selected = reachable.first()
            return mapOf("host" to selected.first, "port" to selected.second, "bps" to 0L)
        }
        var best = reachable.first()
        var bestSpeed = -1L
        for (endpoint in reachable) {
            val speed = try {
                measureFtpSpeed(endpoint.first, endpoint.second, username, password)
            } catch (_: Throwable) {
                0L
            }
            if (speed > bestSpeed) {
                bestSpeed = speed
                best = endpoint
            }
        }
        return mapOf("host" to best.first, "port" to best.second, "bps" to bestSpeed.coerceAtLeast(0L))
    }

    private fun parseEndpoint(raw: String): Pair<String, Int>? {
        val value = raw.trim().removePrefix("ftp://").trimEnd('/')
        if (value.isEmpty()) return null
        if (value.startsWith("[")) {
            val end = value.indexOf(']')
            if (end <= 1) return null
            val host = value.substring(1, end)
            val port = value.substring(end + 1).removePrefix(":").toIntOrNull() ?: return null
            return if (port in 1..65535) host to port else null
        }
        val index = value.lastIndexOf(':')
        if (index <= 0) return null
        val host = value.substring(0, index).trim()
        val port = value.substring(index + 1).trim().toIntOrNull() ?: return null
        return if (host.isNotEmpty() && port in 1..65535) host to port else null
    }

    private fun probeEndpoint(host: String, port: Int): Boolean {
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), 900)
                true
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun measureFtpSpeed(host: String, port: Int, username: String, password: String): Long {
        val client = FTPClient()
        client.connectTimeout = 3_000
        client.defaultTimeout = 6_000
        try {
            client.setDataTimeout(Duration.ofSeconds(6))
        } catch (_: Throwable) {
        }
        try {
            client.connect(host, port)
            if (!client.login(username.ifBlank { "andoc" }, password)) return 0L
            client.enterLocalPassiveMode()
            if (!client.setFileType(FTP.BINARY_FILE_TYPE)) return 0L
            enterFtpDir(client, BackupPaths.REMOTE_PATH)
            val input = client.retrieveFileStream(BackupPaths.SPEEDTEST_NAME) ?: return 0L
            var total = 0L
            val started = System.nanoTime()
            input.use { stream ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val read = stream.read(buffer)
                    if (read <= 0) break
                    total += read
                }
            }
            val elapsedMs = ((System.nanoTime() - started) / 1_000_000L).coerceAtLeast(1L)
            try {
                client.completePendingCommand()
            } catch (_: Throwable) {
            }
            return if (total > 0L) total * 1000L / elapsedMs else 0L
        } finally {
            try {
                if (client.isConnected) client.logout()
            } catch (_: Throwable) {
            }
            try {
                if (client.isConnected) client.disconnect()
            } catch (_: Throwable) {
            }
        }
    }

    private fun parseFtpEndpoint(config: RemoteBackupConfig): Pair<String, Int> {
        val raw = config.host.trim()
        val scheme = if (config.protocol == "ftps") "ftps" else "ftp"
        val withScheme = if (raw.contains("://")) raw else "$scheme://$raw"
        val uri = try {
            URI(withScheme)
        } catch (_: Throwable) {
            throw RemoteStoreException("remote_config", "Invalid server address")
        }
        val host = uri.host?.takeIf { it.isNotBlank() } ?: raw.substringAfter("://").substringBefore('/').substringBefore(':')
        if (host.isBlank()) throw RemoteStoreException("remote_config", "Invalid server address")
        val port = if (uri.port > 0) uri.port else config.port
        return host to port
    }

    private fun enterFtpDir(client: FTPClient, dir: String) {
        if (dir.isEmpty()) return
        if (dir.startsWith("/")) {
            if (!client.changeWorkingDirectory("/")) {
                throw RemoteStoreException("remote_failed", "FTP CWD / ${client.replyCode} ${client.replyString}")
            }
        }
        for (part in dir.split('/').filter { it.isNotEmpty() }) {
            if (client.changeWorkingDirectory(part)) continue
            if (!client.makeDirectory(part) || !client.changeWorkingDirectory(part)) {
                throw RemoteStoreException("remote_failed", "FTP mkdir $part ${client.replyCode} ${client.replyString}")
            }
        }
    }

    private fun uploadHttp(config: RemoteBackupConfig, name: String, write: (OutputStream) -> Unit) {
        ensureHttpDir(config)
        val conn = openHttp(config, "PUT", httpFileUrl(config, name))
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", "application/octet-stream")
        conn.setChunkedStreamingMode(1 shl 20)
        var failure: Throwable? = null
        try {
            conn.outputStream.use { write(it) }
            val code = conn.responseCode
            if (code !in 200..299) throw httpError(code)
        } catch (e: Throwable) {
            failure = if (e is RemoteStoreException) e else RemoteStoreException("remote_failed", e.message ?: e.javaClass.simpleName)
        } finally {
            conn.disconnect()
        }
        if (failure != null) {
            try {
                deleteHttp(config, name)
            } catch (_: Throwable) {
            }
            throw failure
        }
    }

    private fun downloadHttp(config: RemoteBackupConfig, name: String, read: (InputStream, Long) -> Unit) {
        val conn = openHttp(config, "GET", httpFileUrl(config, name))
        try {
            val code = conn.responseCode
            if (code !in 200..299) throw httpError(code)
            val size = if (conn.contentLengthLong > 0) conn.contentLengthLong else 0L
            val input = try {
                conn.inputStream
            } catch (e: IOException) {
                throw RemoteStoreException("remote_failed", e.message ?: "HTTP read failed")
            }
            input.use { read(it, size) }
        } catch (e: RemoteStoreException) {
            throw e
        } catch (e: IOException) {
            throw RemoteStoreException("remote_failed", e.message ?: "HTTP failed")
        } finally {
            conn.disconnect()
        }
    }

    private fun listHttp(config: RemoteBackupConfig): List<RemoteBackupFile> {
        val url = httpDirUrl(config)
        val body = """<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:getcontentlength/><d:getlastmodified/><d:resourcetype/></d:prop></d:propfind>"""
            .toByteArray(Charsets.UTF_8)
        val conn = openHttp(config, "PROPFIND", url)
        conn.doOutput = true
        conn.setFixedLengthStreamingMode(body.size)
        conn.setRequestProperty("Depth", "1")
        conn.setRequestProperty("Content-Type", "application/xml; charset=utf-8")
        try {
            conn.outputStream.use { it.write(body) }
            val code = conn.responseCode
            if (code !in 200..299) throw httpError(code)
            val result = ArrayList<RemoteBackupFile>()
            conn.inputStream.use { input ->
                val parser = Xml.newPullParser()
                parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
                parser.setInput(input, null)
                var href = ""
                var size = 0L
                var modified = 0L
                var collection = false
                var event = parser.next()
                while (event != XmlPullParser.END_DOCUMENT) {
                    if (event == XmlPullParser.START_TAG) {
                        when (parser.name.substringAfter(':').lowercase(Locale.US)) {
                            "response" -> {
                                href = ""
                                size = 0L
                                modified = 0L
                                collection = false
                            }
                            "href" -> href = readXmlText(parser)
                            "getcontentlength" -> size = readXmlText(parser).trim().toLongOrNull() ?: 0L
                            "getlastmodified" -> modified = parseHttpDate(readXmlText(parser).trim())
                            "collection" -> collection = true
                        }
                    } else if (event == XmlPullParser.END_TAG &&
                        parser.name.substringAfter(':').equals("response", ignoreCase = true)
                    ) {
                        if (!collection) {
                            val path = try {
                                URI(href).path ?: href
                            } catch (_: Throwable) {
                                href
                            }
                            val fileName = path.trimEnd('/').substringAfterLast('/')
                            if (fileName.lowercase(Locale.US).endsWith(".img")) {
                                result.add(RemoteBackupFile(fileName, size.coerceAtLeast(0L), modified))
                            }
                        }
                    }
                    event = parser.next()
                }
            }
            return result.sortedWith(compareByDescending<RemoteBackupFile> { it.modified }.thenByDescending { it.name })
        } catch (e: RemoteStoreException) {
            throw e
        } catch (e: IOException) {
            throw RemoteStoreException("remote_failed", e.message ?: "WebDAV PROPFIND failed")
        } catch (e: Throwable) {
            throw RemoteStoreException("remote_failed", "${e.javaClass.simpleName}: ${e.message ?: "WebDAV list failed"}")
        } finally {
            conn.disconnect()
        }
    }

    private fun readXmlText(parser: XmlPullParser): String {
        val sb = StringBuilder()
        var event = parser.next()
        while (event != XmlPullParser.END_TAG) {
            if (event == XmlPullParser.TEXT) sb.append(parser.text)
            event = parser.next()
        }
        return sb.toString()
    }

    private fun parseHttpDate(raw: String): Long {
        if (raw.isEmpty()) return 0L
        return try {
            val format = SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss zzz", Locale.US)
            format.timeZone = TimeZone.getTimeZone("GMT")
            format.parse(raw)?.time ?: 0L
        } catch (_: Throwable) {
            0L
        }
    }

    private fun ensureHttpDir(config: RemoteBackupConfig) {
        val dir = config.normalizedPath
        if (dir.isEmpty()) return
        var current = httpBase(config)
        for (segment in dir.split('/').filter { it.isNotEmpty() }) {
            current += "/" + encodeSegment(segment)
            val conn = openHttp(config, "MKCOL", current)
            try {
                val code = conn.responseCode
                if (code in 200..299 || code == 405) continue
                throw httpError(code)
            } finally {
                conn.disconnect()
            }
        }
    }

    private fun deleteHttp(config: RemoteBackupConfig, name: String) {
        val conn = openHttp(config, "DELETE", httpFileUrl(config, name))
        try {
            val code = conn.responseCode
            if (code !in 200..299 && code != 404) throw httpError(code)
        } finally {
            conn.disconnect()
        }
    }

    private fun openHttp(config: RemoteBackupConfig, method: String, url: String): HttpURLConnection {
        val conn = try {
            URI(url).toURL().openConnection() as HttpURLConnection
        } catch (e: Throwable) {
            throw RemoteStoreException("remote_config", "Invalid server address")
        }
        conn.requestMethod = method
        conn.connectTimeout = 15_000
        conn.readTimeout = 120_000
        conn.useCaches = false
        conn.instanceFollowRedirects = true
        if (conn is HttpsURLConnection && config.insecure) {
            conn.sslSocketFactory = trustAllContext().socketFactory
            conn.hostnameVerifier = HostnameVerifier { _, _ -> true }
        }
        if (config.username.isNotEmpty()) {
            val token = Base64.encodeToString("${config.username}:${config.password}".toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
            conn.setRequestProperty("Authorization", "Basic $token")
        }
        return conn
    }

    private fun httpBase(config: RemoteBackupConfig): String {
        val raw = config.host.trim().trimEnd('/')
        val withScheme = if (raw.contains("://")) raw else "https://$raw"
        val uri = try {
            URI(withScheme)
        } catch (_: Throwable) {
            throw RemoteStoreException("remote_config", "Invalid WebDAV address")
        }
        val scheme = uri.scheme?.lowercase(Locale.US) ?: ""
        if (scheme != "http" && scheme != "https") throw RemoteStoreException("remote_config", "WebDAV requires http:// or https://")
        val host = uri.host?.takeIf { it.isNotBlank() } ?: throw RemoteStoreException("remote_config", "Invalid WebDAV address")
        val port = if (uri.port > 0) uri.port else config.port
        val defaultPort = if (scheme == "http") 80 else 443
        val authority = if (port > 0 && port != defaultPort) "$host:$port" else host
        val basePath = uri.rawPath?.trimEnd('/') ?: ""
        return "$scheme://$authority$basePath"
    }

    private fun httpDirUrl(config: RemoteBackupConfig): String {
        val base = httpBase(config)
        val dir = config.normalizedPath
        if (dir.isEmpty()) return base
        return base + "/" + dir.split('/').filter { it.isNotEmpty() }.joinToString("/") { encodeSegment(it) }
    }

    private fun httpFileUrl(config: RemoteBackupConfig, name: String): String {
        return httpDirUrl(config) + "/" + encodeSegment(name)
    }

    private fun encodeSegment(segment: String): String = URLEncoder.encode(segment, "UTF-8").replace("+", "%20")

    private fun httpError(code: Int): RemoteStoreException {
        return when (code) {
            401, 403 -> RemoteStoreException("remote_auth", "HTTP $code")
            404 -> RemoteStoreException("remote_not_found", "HTTP $code")
            else -> RemoteStoreException("remote_failed", "HTTP $code")
        }
    }

    private fun trustAllContext(): SSLContext {
        val trustManager = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {
            }

            override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
            }

            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
        }
        val context = SSLContext.getInstance("TLS")
        context.init(null, arrayOf<TrustManager>(trustManager), SecureRandom())
        return context
    }
}
