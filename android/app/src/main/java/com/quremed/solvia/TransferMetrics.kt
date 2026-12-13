package com.quremed.solvia

import java.net.SocketTimeoutException
import java.io.IOException
import javax.net.ssl.SSLException
import java.util.Locale

/** Only closed categories enter the counters. Never retain a URL path, exception or JSON. */
internal enum class Channel(val title: String) {
    CENTER("Центр і сесія"), VISITS("Розклад"), CARDS("Картки пацієнтів"),
    NOTES("Консультації"), MESSAGES("Повідомлення"), SHIFT("Зміни та звіти"),
    SYNC("Синхронізація"), OTHER("Інші запити");

    companion object {
        fun of(path: String) = when (path.substringBefore('?').removePrefix("/api/").substringBefore('/')) {
            "login", "logout", "me", "health", "client-status", "account", "settings" -> CENTER
            "appointments" -> VISITS
            "patients", "rehab-goals", "assessments", "discharges", "referrals" -> CARDS
            "consultations", "supervisions" -> NOTES
            "workflow-events", "staff" -> MESSAGES
            "shift-day", "shift-reports" -> SHIFT
            "mobile-status", "mobile-recovery" -> SYNC
            else -> OTHER
        }
    }
}

internal data class Totals(
    val attempts: Long = 0, val replies: Long = 0, val failures: Long = 0,
    val rx: Long = 0, val tx: Long = 0
) {
    operator fun plus(b: Totals) = Totals(attempts + b.attempts, replies + b.replies,
        failures + b.failures, rx + b.rx, tx + b.tx)
}

internal class Sample(val channel: Channel) {
    private val start = System.nanoTime()
    var status = 0
    var sent = 0L
    var received = 0L
    fun elapsed() = ((System.nanoTime() - start) / 1_000_000).coerceAtLeast(0)
    fun reason(error: Exception?) = when {
        status in 300..599 -> "HTTP $status"
        error is SSLException -> "Помилка TLS"
        error is SocketTimeoutException -> "Час очікування вичерпано"
        error is IOException -> "Збій мережі"
        error != null -> "Некоректна відповідь"
        else -> null
    }
}

internal data class TransferView(
    val rows: Map<Channel, Totals> = emptyMap(),
    val lastMs: Long? = null, val lastSuccess: Long? = null, val lastError: String? = null
) {
    val total get() = rows.values.fold(Totals(), Totals::plus)
}

/** Per server, per process. Immutable copies let UI read while three workers complete. */
internal class TransferMeter {
    private val values = linkedMapOf<String, TransferView>()
    @Synchronized fun read(base: String) = values[base] ?: TransferView()
    @Synchronized fun record(base: String, s: Sample, error: Exception?) {
        val old = read(base)
        val reason = s.reason(error)
        val entry = Totals(1, if(s.status >= 100) 1 else 0, if(reason != null) 1 else 0, s.received, s.sent)
        val row = (old.rows[s.channel] ?: Totals()) + entry
        values[base] = TransferView(old.rows + (s.channel to row), s.elapsed(),
            if(reason == null) System.currentTimeMillis() else old.lastSuccess, reason ?: old.lastError)
        if (values.size > 12) values.remove(values.keys.first())
    }
}

internal fun amount(bytes: Long) = when {
    bytes < 1024 -> "$bytes Б"
    bytes < 1048576 -> String.format(Locale.ROOT,"%.1f КіБ", bytes / 1024.0)
    else -> String.format(Locale.ROOT,"%.1f МіБ", bytes / 1048576.0)
}
