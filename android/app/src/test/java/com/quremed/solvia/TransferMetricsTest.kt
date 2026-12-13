package com.quremed.solvia

import java.net.SocketTimeoutException
import javax.net.ssl.SSLException
import org.junit.Assert.*
import org.junit.Test
import kotlin.concurrent.thread

class TransferMetricsTest {
    @Test fun aggregateAndIsolate() {
        val m = TransferMeter()
        val ok = Sample(Channel.of("/api/appointments?date=2030-05-01"))
        ok.status = 200
        ok.sent = 1024
        ok.received = 3072
        m.record("a", ok, null)
        val first = m.read("a")
        val denied = Sample(Channel.of("/api/patients/1234?name=example"))
        denied.status = 403
        m.record("a", denied, IllegalStateException("private"))
        assertEquals(Totals(1,1,0,3072,1024), first.total)
        assertEquals(Totals(2,2,1,3072,1024), m.read("a").total)
        assertEquals("HTTP 403", m.read("a").lastError)
        assertEquals(first.lastSuccess, m.read("a").lastSuccess)
        assertEquals(Totals(), m.read("b").total)
        assertEquals(setOf(Channel.VISITS, Channel.CARDS), m.read("a").rows.keys)
        for (s in listOf("private","1234?","example")) assertFalse(m.read("a").toString().contains(s))
    }

    @Test fun networkFailureIsNotAReply() {
        val m = TransferMeter()
        val s = Sample(Channel.SYNC)
        m.record("a", s, SocketTimeoutException("private"))
        assertEquals(Totals(1,0,1,0,0),m.read("a").total)
        assertNull(m.read("a").lastSuccess)
        assertEquals("Час очікування вичерпано", m.read("a").lastError)
        assertEquals("Помилка TLS", s.reason(SSLException("private")))
    }

    @Test fun concurrentWorkersDoNotLoseCounts() {
        val m = TransferMeter()
        val workers = List(4) {
            thread {
                repeat(1000) { m.record("a",Sample(Channel.NOTES).apply {status=201; sent=4; received=2},null) }
            }
        }
        workers.forEach { it.join() }
        assertEquals(Totals(4000,4000,0,8000,16000),m.read("a").total)
    }

    @Test fun unitsAndUnknownRoutes() {
        assertEquals("1023 Б", amount(1023))
        assertEquals("1.0 КіБ", amount(1024))
        assertEquals("1.0 МіБ", amount(1048576))
        assertEquals(Channel.OTHER,Channel.of("/api/unknown/something"))
    }

    @Test fun demoQueue() {
        val demo = CarePanel.Demo()
        demo.toggle()
        demo.advance(0)
        assertEquals(0, demo.waiting)
        demo.advance(0)
        demo.advance(0)
        assertEquals(1, demo.waiting)
        demo.toggle()
        assertEquals(0, demo.waiting)
        assertEquals(2, demo.stages[0])
        assertEquals(0, CarePanel.Demo().stages[0])
    }
}
