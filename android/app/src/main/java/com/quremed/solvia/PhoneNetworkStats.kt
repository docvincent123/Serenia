package com.quremed.solvia

import android.content.Context

/** Counts application requests/responses, not TCP packets; no payloads are stored. */
object PhoneNetworkStats {
    private fun preferences(c: Context)=c.getSharedPreferences("solvia_network_stats",0)
    @Synchronized private fun add(c: Context,server: String,key: String) {
        val p=preferences(c);val name="$server|$key";p.edit().putLong(name,p.getLong(name,0)+1).apply()
    }
    fun sent(c: Context,server: String)=add(c,server,"tx")
    fun received(c: Context,server: String)=add(c,server,"rx")
    fun failed(c: Context,server: String)=add(c,server,"errors")
    @Synchronized fun snapshot(c: Context,server: String): Triple<Long,Long,Long> {
        val p=preferences(c);return Triple(p.getLong("$server|rx",0),p.getLong("$server|tx",0),p.getLong("$server|errors",0))
    }
}

internal val transferMeter = TransferMeter()

/** Byte counts refer to complete UTF-8 bodies, excluding headers, transport and compression. */
internal fun java.net.HttpURLConnection.writeJson(data: org.json.JSONObject, s: Sample) {
    val bytes = data.toString().toByteArray(Charsets.UTF_8)
    outputStream.use { it.write(bytes) }
    s.sent = bytes.size.toLong()
}

internal fun java.net.HttpURLConnection.readJsonText(s: Sample): String {
    val stream = if (s.status in 200..299) inputStream else errorStream
    val bytes = stream?.use { it.readBytes() } ?: return ""
    s.received = bytes.size.toLong()
    return String(bytes, Charsets.UTF_8)
}

internal inline fun <T> Context.measuredCall(base: String, path: String,
        call: (java.net.HttpURLConnection, Sample) -> T): T {
    val sample = Sample(Channel.of(path))
    var issue: Exception? = null
    var connection: java.net.HttpURLConnection? = null
    try {
        connection = java.net.URL(base + path).openConnection() as java.net.HttpURLConnection
        return call(connection, sample)
    } catch (e: Exception) {
        issue = e
        throw e
    } finally {
        // Telemetry cannot veto a successful consultation or trigger duplicate delivery.
        runCatching {
            transferMeter.record(base, sample, issue)
            PhoneNetworkStats.sent(this, base)
            if (sample.status >= 100) PhoneNetworkStats.received(this, base)
            if (sample.reason(issue) != null) PhoneNetworkStats.failed(this, base)
        }
        connection?.disconnect()
    }
}
