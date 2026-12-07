package com.quremed.solvia

import java.time.LocalDate

import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException
import java.util.UUID

class OfflineWorkflowTest {
    @Test fun ukrainianAndEmojiLimitsMatchServerWithoutBreakingCharacters() {
        val filter = Utf8LengthFilter(8)
        val value = filter.filter("аб🙂в", 0, 5, android.text.SpannableString(""), 0, 0).toString()
        assertEquals("аб🙂", value)
        assertEquals(8, value.toByteArray(Charsets.UTF_8).size)
        val replacing = Utf8LengthFilter(6).filter("🙂а", 0, 3, android.text.SpannableString("абв"), 1, 2).toString()
        assertEquals("", replacing)
    }
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    private fun store(user: Long = 42, server: String = "https://" + UUID.randomUUID() + ".invalid") = OfflineStore(context, server, user)
    private fun payload(key: String = UUID.randomUUID().toString()) = JSONObject().put("client_key", key).put("patient_id", 7)
        .put("appointment_id", 12).put("note", "Повний незмінний запис українською").put("duration_minutes", 60)
    @Test fun cacheIsEncryptedScopedAndExpires() {
        val server = "https://" + UUID.randomUUID() + ".invalid"
        val first = store(1, server); val other = store(2, server)
        first.saveCache("/api/patients/7", JSONObject().put("name", "Секретне ім’я"), 1000)
        assertEquals("Секретне ім’я", (first.cache("/api/patients/7", 2000) as JSONObject).getString("name"))
        assertNull(other.cache("/api/patients/7", 2000))
        assertNull(first.cache("/api/patients/7", 1001 + OfflineStore.CACHE_TTL))
        assertFalse(context.getSharedPreferences("solvia_offline_v1", 0).all.values.any { it.toString().contains("Секретне ім’я") })
        first.forgetCache("/api/patients/7"); assertNull(first.cache("/api/patients/7", 2000))
    }
    @Test fun offlineSessionExpiresAndLogoutRevokesIt() {
        val cache = store(); cache.saveSession(JSONObject().put("id", 42).put("role", "psychologist"), "synthetic-token", 1000)
        assertNotNull(cache.session(2000)); assertNull(cache.session(1000 + OfflineStore.SESSION_TTL))
        cache.revokeSession(); assertNull(cache.session(2000))
    }
    @Test fun lostAcknowledgementRetriesSamePayloadAfterRestartWithoutDuplicate() {
        val server = "https://" + UUID.randomUUID() + ".invalid"; val cache = store(42, server)
        val original = payload(); cache.enqueue(original, "Тест")
        val committed = mutableMapOf<String, String>(); var dropResponse = true
        val transport: (JSONObject) -> JSONObject = { request ->
            val key = request.getString("client_key")
            if(committed.containsKey(key)) assertEquals(committed[key], request.toString()) else committed[key] = request.toString()
            if(dropResponse) { dropResponse = false; throw IOException("Відповідь втрачено") }
            JSONObject().put("id", 77)
        }
        ConsultationSync(cache, transport).run()
        assertEquals("pending", cache.queue().getJSONObject(0).getString("state"))
        val reopened = store(42, server); ConsultationSync(reopened, transport).run()
        assertEquals(1, committed.size)
        assertEquals("sent", reopened.queue().getJSONObject(0).getString("state"))
        assertEquals(77, reopened.queue().getJSONObject(0).getLong("server_id"))
        ConsultationSync(reopened) { fail("Acknowledged requests must not be resent"); JSONObject() }.run()
    }
    @Test fun consultationWithReferralWaitsForBothAcknowledgements() {
        val cache = store()
        val original = payload().put("referral", JSONObject().put("destination_type", "Психіатр"))
        cache.enqueue(original, "Тест")
        assertEquals("/api/consultations/with-referral", ConsultationSync.path(original))
        ConsultationSync(cache) { throw SyncFailure(404, "Не знайдено") }.run()
        assertEquals("pending", cache.queue().getJSONObject(0).getString("state"))
        ConsultationSync(cache) { JSONObject().put("id", 77) }.run()
        assertEquals("pending", cache.queue().getJSONObject(0).getString("state"))
        ConsultationSync(cache) { request ->
            assertEquals(original.toString(), request.toString())
            JSONObject().put("id", 77).put("referral_id", 24)
        }.run()
        assertEquals("sent", cache.queue().getJSONObject(0).getString("state"))
    }
    @Test fun pendingPayloadCannotChangeAndDuplicateTapIsIdempotent() {
        val cache = store(); val original = payload(); cache.enqueue(original, "Тест"); cache.enqueue(original, "Тест")
        assertEquals(1, cache.queue().length())
        try { cache.enqueue(JSONObject(original.toString()).put("note", "Інший текст"), "Тест"); fail("Must reject mutation") } catch(_: IllegalStateException) { }
        assertEquals(original.getString("note"), cache.queue().getJSONObject(0).getJSONObject("payload").getString("note"))
    }
    @Test fun conflictIsVisibleAndDoesNotPreventIndependentConsultation() {
        val cache = store(); val first = payload(); val second = payload().put("patient_id", 8)
        cache.enqueue(first, "Перший"); cache.enqueue(second, "Другий")
        ConsultationSync(cache) { request ->
            if(request.getLong("patient_id") == 7L) throw SyncFailure(409, "Чернетку змінено на іншому пристрої")
            JSONObject().put("id", 99)
        }.run()
        assertEquals("blocked", cache.queue().getJSONObject(0).getString("state"))
        assertTrue(cache.queue().getJSONObject(0).getString("error").contains("іншому пристрої"))
        assertEquals("sent", cache.queue().getJSONObject(1).getString("state"))
        assertEquals(first.getString("note"), cache.queue().getJSONObject(0).getJSONObject("payload").getString("note"))
    }
    @Test fun expiredAuthorizationRetainsQueueAndStopsTransmission() {
        val cache = store(); cache.enqueue(payload(), "Тест"); cache.enqueue(payload().put("patient_id", 8), "Тест 2")
        var count = 0
        assertFalse(ConsultationSync(cache) { count++; throw SyncFailure(401, "Сесію завершено") }.run())
        assertEquals(1, count); assertEquals(2, cache.queue().length())
        assertEquals("pending", cache.queue().getJSONObject(0).getString("state"))
    }
    private fun views(view: View): List<View> = listOf(view) + if(view is ViewGroup) (0 until view.childCount).flatMap { views(view.getChildAt(it)) } else emptyList()
    private fun formField(dialog: android.app.AlertDialog, hint: String): EditText =
        views(dialog.window!!.decorView).filterIsInstance<EditText>().first { it.hint.toString() == hint }

    private fun capture(scenario: ActivityScenario<MainActivity>, name: String) {
        var activity: MainActivity? = null
        scenario.onActivity {
            activity = it
            it.window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
            val dialog = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(it) as? android.app.AlertDialog
            dialog?.window?.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        }
        InstrumentationRegistry.getInstrumentation().waitForIdleSync()
        Thread.sleep(350)
        val image = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot() ?: return
        val folder = java.io.File(activity!!.getExternalFilesDir(null), "previews").apply { mkdirs() }
        java.io.File(folder, "$name.png").outputStream().use { image.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }; image.recycle()
        scenario.onActivity {
            it.window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
            val dialog = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(it) as? android.app.AlertDialog
            dialog?.window?.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        }
    }
    @Test fun shiftListsSeparateGroupCompletionAndPendingOfflineNotes() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity { activity ->
                val server="https://" + UUID.randomUUID() + ".invalid"
                val cache=OfflineStore(activity,server,42)
                cache.saveSession(JSONObject().put("id",42).put("role","psychologist"),"synthetic-token")
                val day=java.time.LocalDate.now().toString()
                val patients=JSONArray().put(JSONObject().put("id",7).put("name","Завершений учасник").put("patient_no","12345").put("completed_at",day+"T09:55"))
                    .put(JSONObject().put("id",8).put("name","Учасник у черзі").put("patient_no","54321").put("arrived_at",day+"T08:55"))
                cache.saveCache("/api/appointments?date=$day",JSONArray().put(JSONObject().put("id",12).put("status","confirmed")
                    .put("start",day+"T09:00").put("end",day+"T10:00").put("room","Кабінет 1").put("patients",patients)))
                cache.enqueue(payload().put("patient_id",8),"Учасник у черзі")
                for((name,value) in listOf("server" to server,"token" to "synthetic-token","role" to "psychologist","userId" to 42L,"userName" to "Тестовий психолог","workspaceReady" to true,"offlineMode" to true))
                    MainActivity::class.java.getDeclaredField(name).apply { isAccessible=true }.set(activity,value)
                MainActivity::class.java.getDeclaredMethod("renderHomeScreen",String::class.java).apply { isAccessible=true }.invoke(activity,"active")
            }
            var ready=false
            val deadline=System.currentTimeMillis()+5000
            while(!ready && System.currentTimeMillis()<deadline) {
                scenario.onActivity { activity -> ready=views(activity.window.decorView).filterIsInstance<Button>().any { it.text.toString()=="Активні" } }
                if(!ready) Thread.sleep(50)
            }
            assertTrue("Cached shift tabs must render",ready)
            scenario.onActivity { activity ->
                val root=activity.window.decorView
                val labels=views(root).filterIsInstance<TextView>().map { it.text.toString() }
                assertFalse(labels.contains("Учасник у черзі")); assertFalse(labels.contains("Завершений учасник"))
                assertFalse(labels.contains("Збережено на телефоні · очікує передавання"))
                assertFalse(views(root).filterIsInstance<Button>().any { it.text.toString()=="Почати консультацію" })
                assertTrue("Menu control must be visible and operable",
                    views(root).any { it.isShown && it.isClickable && it.contentDescription=="Відкрити меню психолога" })
            }
            scenario.onActivity { activity ->
                val content = activity.findViewById<ViewGroup>(android.R.id.content).getChildAt(0)
                val callback = MainActivity::class.java.getDeclaredField("homeAppointmentsRefresh").apply { isAccessible=true }.get(activity) as (JSONArray) -> Unit
                val updated = JSONArray().put(JSONObject().put("id",999).put("status","confirmed").put("start",LocalDate.now().toString()+"T00:01").put("end",LocalDate.now().toString()+"T01:01").put("patients",JSONArray().put(JSONObject().put("id",77).put("name","Незавершений прийом"))))
                callback(updated)
                assertSame(content,activity.findViewById<ViewGroup>(android.R.id.content).getChildAt(0))
                assertTrue(views(activity.window.decorView).filterIsInstance<TextView>().any { it.text.toString()=="Незавершений прийом" })
                assertTrue(views(activity.window.decorView).filterIsInstance<Button>().any { it.text.toString()=="Пацієнт прибув" })
                val base=MainActivity::class.java.getDeclaredField("server").apply { isAccessible=true }.get(activity) as String
                callback(OfflineStore(activity,base,42).cache("/api/appointments?date="+LocalDate.now()) as JSONArray)
            }
            capture(scenario,"shift-active")
            scenario.onActivity { activity ->
                views(activity.window.decorView).filterIsInstance<Button>().first { it.text.toString()=="Архів" }.performClick()
                val labels=views(activity.window.decorView).filterIsInstance<TextView>().map { it.text.toString() }
                assertTrue(labels.contains("Архів зміни"))
                assertTrue(labels.contains("Завершений учасник")); assertTrue(labels.contains("Учасник у черзі"))
                assertTrue(labels.contains("Збережено на телефоні · очікує передавання"))
                val indicator = views(activity.window.decorView).first { it.tag == "unsent:8:12" }
                assertEquals(View.VISIBLE, indicator.visibility)
                val cache = OfflineStore(activity, MainActivity::class.java.getDeclaredField("server").apply { isAccessible=true }.get(activity) as String, 42)
                MainActivity::class.java.getDeclaredMethod("updateTransferIndicators").apply { isAccessible=true }.invoke(activity)
                assertEquals(View.VISIBLE, indicator.visibility)
                cache.mark(cache.queue().getJSONObject(0).getJSONObject("payload").getString("client_key"), "sent", serverId=123)
                MainActivity::class.java.getDeclaredMethod("updateTransferIndicators").apply { isAccessible=true }.invoke(activity)
                assertEquals(View.GONE, indicator.visibility)
            }
            capture(scenario,"shift-completed")
        }
    }
    @Test fun consultationCanOpenFromCachedCalendarAndFinishWithoutWifi() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario -> scenario.onActivity { activity ->
            val server = "https://" + UUID.randomUUID() + ".invalid"
            val cache = OfflineStore(activity, server, 42)
            cache.saveSession(JSONObject().put("id", 42).put("role", "psychologist"), "synthetic-token")
            val day = java.time.LocalDate.now().toString()
            cache.saveCache("/api/appointments?date=$day", JSONArray().put(JSONObject().put("id", 12).put("status", "confirmed")
                .put("start", "$day" + "T09:00").put("patients", JSONArray().put(JSONObject().put("id", 7).put("name", "Тест")))))
            for((name,value) in listOf("server" to server, "token" to "synthetic-token", "role" to "psychologist", "userId" to 42L, "workspaceReady" to true, "offlineMode" to true))
                MainActivity::class.java.getDeclaredField(name).apply { isAccessible = true }.set(activity, value)
            MainActivity::class.java.getDeclaredMethod("consultationDialog", Long::class.javaPrimitiveType, String::class.java).apply { isAccessible = true }.invoke(activity, 7L, "Тест")
        }
            InstrumentationRegistry.getInstrumentation().waitForIdleSync()
            // apiAsync posts cached result from its serial worker.
            val deadline = System.currentTimeMillis() + 5000
            var opened = false
            while(!opened && System.currentTimeMillis() < deadline) {
                scenario.onActivity { activity -> opened = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(activity) != null }
                if(!opened) Thread.sleep(50)
            }
            assertTrue("Cached consultation form must open", opened)
            var scrollReady = false
            val layoutDeadline = System.currentTimeMillis() + 3000
            while(!scrollReady && System.currentTimeMillis() < layoutDeadline) {
                scenario.onActivity { activity ->
                    val dialog = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(activity) as android.app.AlertDialog
                    scrollReady = views(dialog.window!!.decorView).filterIsInstance<android.widget.ScrollView>().first { it.tag == "consultation-scroll" }.canScrollVertically(1)
                }
                if(!scrollReady) Thread.sleep(30)
            }
            assertTrue("The actual consultation document must scroll", scrollReady)
            scenario.onActivity { activity ->
                val dialog = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(activity) as android.app.AlertDialog
                val form = views(dialog.window!!.decorView)
                assertFalse(form.filterIsInstance<Button>().any { it.text.toString() == "Інструменти запису" })
                assertFalse(form.filterIsInstance<EditText>().any { it.hint?.toString()?.contains("Тривалість") == true })
                assertEquals(2, form.filterIsInstance<android.widget.Spinner>().size)
            }
            scenario.onActivity { activity ->
                val dialog = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(activity) as android.app.AlertDialog
                val note = views(dialog.window!!.decorView).filterIsInstance<EditText>().first { it.hint.toString().contains("Приватна нотатка") }
                assertTrue("All clinical sections must belong to one scroll form", note.isShown)
                assertFalse(views(dialog.window!!.decorView).filterIsInstance<Button>().any { it.text.toString() in listOf("1","2","3","4","5","Далі","Чернетка") })
                val scroll = views(dialog.window!!.decorView).filterIsInstance<android.widget.ScrollView>().first { it.tag == "consultation-scroll" }
                assertTrue(scroll.canScrollVertically(1))
                scroll.scrollTo(0, note.top + (note.parent as View).top)
                formField(dialog, "Опишіть проведену роботу").setText("Консультація завершена без Wi-Fi")
                views(dialog.window!!.decorView).filterIsInstance<Button>().first { it.text.toString() == "Додати направлення" }.performClick()
            }
            InstrumentationRegistry.getInstrumentation().waitForIdleSync()
            scenario.onActivity {
                val windows = android.view.inspector.WindowInspector.getGlobalWindowViews().flatMap(::views)
                windows.filterIsInstance<EditText>().first { it.hint.toString().startsWith("Причина направлення") }.setText("Тестова причина")
                windows.filterIsInstance<Button>().first { it.text.toString().equals("Додати до консультації", ignoreCase = true) }.performClick()
            }
            capture(scenario, "consultation-work")
            scenario.onActivity { activity ->
                val dialog = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(activity) as android.app.AlertDialog
                views(dialog.window!!.decorView).filterIsInstance<android.widget.ScrollView>().first { it.tag == "consultation-scroll" }.fullScroll(View.FOCUS_DOWN)
                assertEquals("Завершити", dialog.getButton(android.app.AlertDialog.BUTTON_POSITIVE).text.toString())
                assertEquals("Консультація завершена без Wi-Fi", formField(dialog, "Опишіть проведену роботу").text.toString())
                assertTrue(views(dialog.window!!.decorView).filterIsInstance<TextView>().any { it.text.toString() == "Психіатр" })
            }
            capture(scenario, "consultation-finish")
            scenario.onActivity { activity ->
                val dialog = MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(activity) as android.app.AlertDialog
                dialog.getButton(android.app.AlertDialog.BUTTON_POSITIVE).performClick()
            }
            var finished = false
            val finishDeadline = System.currentTimeMillis() + 15000
            while(!finished && System.currentTimeMillis() < finishDeadline) {
                scenario.onActivity { activity ->
                    val server = MainActivity::class.java.getDeclaredField("server").apply { isAccessible = true }.get(activity) as String
                    finished = OfflineStore(activity, server, 42).queue().length() > 0 && MainActivity::class.java.getDeclaredField("consultationWindow").apply { isAccessible = true }.get(activity) == null
                }
                if(!finished) Thread.sleep(50)
            }
            assertTrue("Finalization must enqueue off the UI thread", finished)
            scenario.onActivity { activity ->
                val server = MainActivity::class.java.getDeclaredField("server").apply { isAccessible = true }.get(activity) as String
                val row = OfflineStore(activity, server, 42).queue().getJSONObject(0)
                val finishedPayload = row.getJSONObject("payload")
                assertEquals("Консультація завершена без Wi-Fi", finishedPayload.getString("work_done"))
                assertEquals("Тестова причина", finishedPayload.getJSONObject("referral").getString("reason"))
                assertEquals("pending", row.getString("state"))
                assertNull(DraftStore(activity, server, 42).read(7))
                MainActivity::class.java.getDeclaredMethod("visitDetailsScreen", Long::class.javaPrimitiveType, Long::class.javaPrimitiveType, String::class.java)
                    .apply { isAccessible = true }.invoke(activity,7L,12L,"completed")
                assertTrue(views(activity.window.decorView).filterIsInstance<TextView>().any { it.text.toString() == "Консультація завершена без Wi-Fi" })
                assertTrue(views(activity.window.decorView).filterIsInstance<TextView>().any { it.text.toString() == "Психіатр" })
                assertFalse(views(activity.window.decorView).filterIsInstance<Button>().any { it.text.toString() in listOf("Оформити документ", "Нова консультація", "Підписати") })
            }
        }
    }
}

