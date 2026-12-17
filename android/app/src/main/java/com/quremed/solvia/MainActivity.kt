package com.quremed.solvia

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Build
import android.provider.Settings
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ImageView
import android.widget.ScrollView
import android.widget.Space
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.time.LocalDate
import java.util.concurrent.Executors

private class ApiError(val status: Int, message: String) : Exception(message)

class MainActivity : Activity() {
    private val prefs by lazy { getSharedPreferences("solvia_settings", MODE_PRIVATE) }
    private val io = Executors.newSingleThreadExecutor()
    private val cacheIo = Executors.newSingleThreadExecutor()
    private val appointmentIo = Executors.newSingleThreadExecutor()
    private var cachePreparing = false
    private val openConfigRequest = 4101

    private val bg = MobileUi.background
    private val ink = MobileUi.ink
    private val muted = MobileUi.muted
    private val forest = MobileUi.accent
    private val forestDark = MobileUi.onAccent
    private val forestSoft = MobileUi.soft
    private val line = MobileUi.border

    private val updates by lazy { MobileUpdates(this, { server }, { token }, { consultationWindow == null && !isFinishing && !isDestroyed }) }
    private val serviceStatus by lazy { ServiceStatusMonitor(this,{server}) { base ->
        val result=requestAt(base,"GET","/api/client-status",authToken="") as JSONObject
        val expected=prefs.getString("server_id:$base", "").orEmpty()
        require(expected.isBlank() || result.optString("server_id")==expected) { "Інший сервер Lemvori Care" }
        result
    } }
    private var server = ""
    private var token = ""
    private var role = ""
    private var userName = ""
    private var userId = 0L
    private var consultationWindow: AlertDialog? = null
    private var backAction: (() -> Unit)? = null
    private var sideMenu: android.widget.PopupWindow? = null
    private var workspaceReady = false
    private var selectedNavigation = "home"
    private var sceneEpoch = 0L
    private var pdfPreview: NativePdfPreview? = null
    private var pendingPdf: java.io.File? = null
    private val exportPdfRequest = 4102
    private val offlineUnlockRequest = 4103
    private var pendingOfflineSession: JSONObject? = null
    private var offlineMode = false
    private var syncRunning = false
    private var statusView: TextView? = null
    private var syncTimestampView: TextView? = null
    private var workspaceTitle: TextView? = null
    private var draftIndicatorRefresh: (() -> Unit)? = null
    private val pendingIndicators = mutableListOf<Pair<ImageView, () -> Boolean>>()
    private val draftSyncTick = Runnable { if(token.isNotBlank()) { OfflineSyncJob.schedule(this, server, userId); syncNow() } }
    private fun updateTransferIndicators() {
        pendingIndicators.toList().forEach { (view, pending) -> view.visibility = if(runCatching { pending() }.getOrDefault(true)) View.VISIBLE else View.GONE }
        draftIndicatorRefresh?.invoke()
    }
    private fun unsentIcon() = ImageView(this).apply {
        setImageResource(R.drawable.ic_unsent); contentDescription = "Не передано на сервер"
        setPadding(dp(10), dp(10), dp(10), dp(10))
    }
    private fun scheduleDraftSync() {
        syncHandler.removeCallbacks(draftSyncTick); syncHandler.postDelayed(draftSyncTick, 1800)
    }
    private var lastCacheTime = 0L
    private val syncHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var homeAppointmentsRefresh: ((JSONArray) -> Unit)? = null
    private var workflowHistoryRefresh: (() -> Unit)? = null
    private var appointmentRefreshRunning = false
    private val appointmentPrefetchRunning = java.util.concurrent.atomic.AtomicBoolean(false)
    private var appointmentErrorView: TextView? = null
    private val appointmentTick = object : Runnable {
        override fun run() { refreshAppointments(); syncHandler.postDelayed(this,10000) }
    }
    private val syncTick = object : Runnable {
        override fun run() { syncNow(); if(token.isNotBlank()) { updates.check(); refreshStaffMessages() }; syncHandler.postDelayed(this, 60000) }
    }
    private var networkCallback: android.net.ConnectivityManager.NetworkCallback? = null
    private fun offlineStore() = OfflineStore(this, server, userId)
    override fun onResume() { super.onResume(); serviceStatus.resume();updates.resume(); syncHandler.removeCallbacks(syncTick); syncHandler.post(syncTick); syncHandler.removeCallbacks(appointmentTick); syncHandler.post(appointmentTick) }
    override fun onPause() { serviceStatus.pause();syncHandler.removeCallbacks(syncTick); syncHandler.removeCallbacks(appointmentTick); super.onPause() }
    override fun onDestroy() {
        syncHandler.removeCallbacks(syncTick); syncHandler.removeCallbacks(appointmentTick); syncHandler.removeCallbacks(draftSyncTick)
        networkCallback?.let { runCatching { (getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager).unregisterNetworkCallback(it) } }
        consultationWindow?.dismiss(); consultationWindow = null
        pdfPreview?.close(); pdfPreview = null
        sideMenu?.dismiss(); sideMenu = null
        serviceStatus.close();updates.close(); io.shutdown(); cacheIo.shutdown(); appointmentIo.shutdown(); super.onDestroy()
    }
    private fun unavailable(error: Exception) = error is java.io.IOException && error !is javax.net.ssl.SSLException
    private fun updateConnectionStatus() {
        if(token.isBlank()) return
        val count = runCatching { val q = offlineStore().queue(); (0 until q.length()).count { q.getJSONObject(it).optString("state") in listOf("pending", "blocked") } }.getOrDefault(0)
        val syncTime=(offlineStore().cache("/local/sync-status") as? JSONObject)?.optString("server_time").orEmpty()
        syncTimestampView?.apply {
            text = if(syncTime.isBlank()) "" else "Остання синхронізація: " + syncTime.replace('T',' ')
            visibility = if(syncTime.isBlank()) View.GONE else View.VISIBLE
        }
        statusView?.apply {
            setTextColor(if(offlineMode) Color.rgb(152,61,53) else Color.rgb(45,109,76))
            text = if(offlineMode) "○ Офлайн" else "● Онлайн"
            val detail = (if(offlineMode) "Офлайн · копія " + if(lastCacheTime > 0) java.text.SimpleDateFormat("dd.MM HH:mm", java.util.Locale.getDefault()).format(java.util.Date(lastCacheTime)) else "на телефоні" else "Онлайн") +
                (if(count > 0) " · у черзі: $count" else "") + (if(cachePreparing) " · завантаження карток…" else "")
            contentDescription = "Стан підключення: $detail. Відкрити стан передавання."
            tooltipText = detail
        }
    }
    private fun syncNow(refresh: Boolean = false) {
        if(token.isBlank() || role != "psychologist" || syncRunning || isDestroyed) return
        syncRunning = true
        val base = server; val sessionToken = token; val uid = userId
        val store = OfflineStore(this, base, uid)
        io.execute {
            var authExpired = false
            var connected = false
            try {
                val shift = requestAt(base, "GET", "/api/shift-day", authToken = sessionToken)
                connected = true; store.saveCache("/api/shift-day", shift)
                val recovery = RecoverySync(DraftStore(this,base,uid),store) { data ->
                    if(store.session()?.optString("token")!=sessionToken) throw SyncFailure(401,"Потрібен повторний вхід")
                    try {requestAt(base,"POST","/api/mobile-recovery",data,sessionToken) as JSONObject}
                    catch(e:ApiError){throw SyncFailure(e.status,e.message ?: "Помилка відновлення")}
                }
                val recovered = recovery.run()
                val draftsAuthorized = recovered && DraftSync(DraftStore(this, base, uid), store) { method, path, data ->
                    if(store.session()?.optString("token") != sessionToken) throw SyncFailure(401, "Потрібен повторний вхід")
                    try { requestAt(base, method, path, data, sessionToken) as JSONObject }
                    catch(e: ApiError) { throw SyncFailure(e.status, e.message ?: "Помилка сервера") }
                }.run()
                val consultationsAuthorized = draftsAuthorized && ConsultationSync(store) { payload ->
                    try { requestAt(base, "POST", ConsultationSync.path(payload), payload, sessionToken) as JSONObject }
                    catch(e: ApiError) { throw SyncFailure(e.status, e.message ?: "Помилка сервера") }
                }.run()
                val authorized = consultationsAuthorized && recovery.run()
                if(authorized) {
                    val report = DeviceStatus.payload(this, base, uid)
                    val response = requestAt(base, "POST", "/api/mobile-status", report, sessionToken) as JSONObject
                    DeviceStatus.acknowledge(this, base, uid, report, response)
                }
                authExpired = !authorized
                if(authorized && refresh) runOnUiThread { prepareOfflineCache(base, sessionToken, store) }
            } catch(e: ApiError) { authExpired = e.status == 401 }
            catch(_: Exception) { }
            runOnUiThread {
                syncRunning = false
                if(token != sessionToken || server != base || isDestroyed) return@runOnUiThread
                offlineMode = !connected; updateConnectionStatus(); updateTransferIndicators()
                if(authExpired) { store.revokeSession(); logout() }
                else if(refresh) syncScreen()
                else if(selectedNavigation == "messages" && consultationWindow == null) messagesScreen()
            }
        }
    }
    private fun refreshAppointments() {
        if(token.isBlank() || role != "psychologist" || appointmentRefreshRunning || isDestroyed) return
        appointmentRefreshRunning = true
        val base = server; val auth = token; val uid = userId; val profileDay = currentShiftDate()
        appointmentIo.execute {
            val store = OfflineStore(this,base,uid)
            try {
                val snapshot = AppointmentInbox.receive(store,profileDay) { path ->
                    if(token!=auth || server!=base || store.session()?.optString("token")!=auth) throw ApiError(401,"Сесію змінено")
                    requestAt(base,"GET",path,authToken=auth)
                }
                if(token==auth && server==base) {
                    if(!snapshot.shift.optBoolean("open")) {
                        AppointmentReminders.cancelScope(this,base,uid); ShiftNotifications.refresh(this,base,uid)
                        runOnUiThread {
                            if(token==auth && server==base && !isDestroyed) {
                                LiveShiftService.stop(this@MainActivity)
                                offlineMode = false
                                updateConnectionStatus()
                                if(consultationWindow==null && selectedNavigation in listOf("home","archive")) renderShiftGate(snapshot.shift)
                            }
                        }
                    } else {
                        runOnUiThread {
                            if(token==auth && server==base && !isDestroyed) {
                                offlineMode=false;updateConnectionStatus()
                                LiveShiftService.start(this@MainActivity,base,uid)
                                appointmentErrorView?.apply { text="";visibility=View.GONE }
                                if(consultationWindow==null && selectedNavigation in listOf("home","archive")) {
                                    if(homeAppointmentsRefresh!=null && workspaceReady) homeAppointmentsRefresh?.invoke(snapshot.entries)
                                    else renderHomeScreen(if(selectedNavigation=="archive") "completed" else "active")
                                }
                            }
                        }
                        // Deliver the list before downloading other days and patient cards.
                        AppointmentReminders.refreshFromCache(this,base,uid)
                        runCatching { WorkflowNotifications.receive(this,base,uid) { path ->
                            if(token!=auth || server!=base || store.session()?.optString("token")!=auth) throw ApiError(401,"Сесію змінено")
                            requestAt(base,"GET",path,authToken=auth)
                        } }
                        runOnUiThread {
                            if(token==auth && server==base && !isDestroyed) workflowHistoryRefresh?.invoke()
                        }
                        if(!isDestroyed && appointmentPrefetchRunning.compareAndSet(false,true)) cacheIo.execute {
                            try {
                                fun get(path:String):Any {
                                    if(token!=auth || server!=base || store.session()?.optString("token")!=auth) throw ApiError(401,"Сесію змінено")
                                    return requestAt(base,"GET",path,authToken=auth)
                                }
                                AppointmentInbox.cacheMissingCards(store,snapshot.entries,::get)
                                for(day in listOf(LocalDate.now().toString(),LocalDate.now().plusDays(1).toString()).distinct().filter { it!=snapshot.day }) {
                                    val path="/api/appointments?date=$day";store.saveCache(path,get(path))
                                }
                                if(token==auth && server==base) AppointmentReminders.refreshFromCache(this,base,uid)
                            } catch(_:Exception) { /* The received list and existing offline cards stay available. */ }
                            finally { appointmentPrefetchRunning.set(false) }
                        }
                    }
                }
            } catch(e: Exception) {
                runOnUiThread {
                    if(token==auth && server==base && !isDestroyed) {
                        if(e is ApiError && e.status==401) { store.revokeSession();logout() }
                        else {
                            offlineMode=true;updateConnectionStatus()
                            appointmentErrorView?.apply { text="Не вдалося отримати прийоми: "+(e.message ?: "перевірте мережу")+". Повторюємо автоматично.";visibility=View.VISIBLE }
                        }
                    }
                }
            } finally { runOnUiThread { appointmentRefreshRunning=false } }
        }
    }
    private fun prepareOfflineCache(base: String, auth: String, store: OfflineStore) {
        if(cachePreparing) return
        cachePreparing = true; updateConnectionStatus()
        cacheIo.execute {
            var message = "Офлайн-копії оновлено"
            var denied = false
            try { warmCache(base, auth, store); if(token == auth && server == base) AppointmentReminders.refreshFromCache(this, base, userId) }
            catch(e: Exception) { denied = e is ApiError && e.status == 401; message = "Завантаження перервано. Уже завантажені копії збережено." }
            runOnUiThread {
                cachePreparing = false
                if(token == auth && server == base && !isDestroyed) {
                    updateConnectionStatus()
                    if(denied) logout() else Toast.makeText(this, message, Toast.LENGTH_LONG).show()
                }
            }
        }
    }
    private fun warmCache(base: String, auth: String, store: OfflineStore) {
        val ids = mutableSetOf<Long>(); val directory = JSONArray()
        val days = (listOf(currentShiftDate()) + (0..7).map { LocalDate.now().plusDays(it.toLong()).toString() }).distinct()
        for(day in days) {
            val path = "/api/appointments?date=" + day
            val rows = requestAt(base, "GET", path, authToken = auth) as JSONArray
            store.saveCache(path, rows)
            for(i in 0 until rows.length()) {
                val patients = rows.getJSONObject(i).optJSONArray("patients") ?: JSONArray()
                for(j in 0 until patients.length()) {
                    val patient = patients.getJSONObject(j)
                    if(ids.add(patient.optLong("id"))) directory.put(patient)
                }
            }
        }
        store.saveCache("/api/patients", directory)
        for(id in ids) {
            val path = "/api/patients/$id"
            try { store.saveCache(path, requestAt(base, "GET", path, authToken = auth)) }
            catch(e: ApiError) { if(e.status == 401) throw e; store.forgetCache(path) }
        }
    }
    private fun syncScreen() {
        backAction = { renderHomeScreen() }; val body = root(); body.addView(topBar("Стан передавання", ::homeScreen))
        body.addView(caption("Завершені записи зберігаються зашифрованими. Передавання запускається при поверненні мережі. Android також повторює спроби у фоні та після перезавантаження телефона. Якщо сесія закінчилася, увійдіть знову — черга збережеться."))
        body.addView(primary("Синхронізувати й оновити офлайн-копії") { syncNow(refresh = true) })
        val rows = runCatching { offlineStore().queue() }.getOrElse { showError("Не вдалося прочитати чергу. Дані не видалені."); JSONArray() }
        if(rows.length() == 0) body.addView(caption("Черга порожня"))
        for(i in rows.length()-1 downTo 0) {
            val row = rows.getJSONObject(i); val payload = row.getJSONObject("payload"); val state = row.optString("state")
            val item = card(); item.addView(title(row.optString("patient_name"), 18f))
            item.addView(caption(when(state) { "sent" -> "Передано на сервер · №${row.optLong("server_id")}"; "blocked" -> "Потрібна перевірка · ${row.optString("error")}"; "reviewed" -> "Відновлено як чернетку для виправлення"; else -> "Збережено на телефоні · очікує передавання" }))
            item.addView(secondary("Переглянути збережений запис") {
                AlertDialog.Builder(this).setTitle(row.optString("patient_name")).setMessage(
                    listOf("note" to "Нотатка", "request_text" to "Запит", "state_text" to "Стан", "work_done" to "Проведена робота", "goals" to "Цілі", "result_text" to "Результат", "next_plan" to "Подальший план", "homework" to "Домашнє завдання", "recommendations" to "Рекомендації").joinToString("\n\n") { (key, label) -> label + ": " + payload.optString(key) }
                ).setPositiveButton("Закрити", null).show()
            })
            if(state == "blocked") item.addView(secondary("Повторити після перевірки на сервері") {
                offlineStore().mark(payload.getString("client_key"), "pending"); syncNow(refresh = true)
            })
            if(state == "blocked") item.addView(secondary("Відновити текст як чернетку") {
                AlertDialog.Builder(this).setTitle("Відновити для виправлення?")
                    .setMessage("Перевірте історію пацієнта, щоб не створити повторну консультацію. Поточна чернетка цього пацієнта, якщо є, буде замінена збереженим текстом.")
                    .setNegativeButton("Скасувати", null).setPositiveButton("Відновити") { _, _ ->
                        val restored = JSONObject(payload.toString()).put("client_key", java.util.UUID.randomUUID().toString())
                        restored.remove("draft_version"); restored.put("server_version", 0)
                        DraftStore(this, server, userId).save(payload.getLong("patient_id"), restored)
                        offlineStore().mark(payload.getString("client_key"), "reviewed")
                        consultationDialog(payload.getLong("patient_id"), row.optString("patient_name"))
                    }.show()
            })
            body.addView(item); body.addView(spacer())
        }
        val drafts = DraftStore(this, server, userId)
        val cachedPatients = offlineStore().cache("/api/patients") as? JSONArray ?: JSONArray()
        for(id in drafts.patients()) {
            val draft = drafts.read(id) ?: continue
            if(DraftSync.transferred(draft)) continue
            val name = (0 until cachedPatients.length()).map { cachedPatients.getJSONObject(it) }.firstOrNull { it.optLong("id") == id }?.optString("name") ?: "Пацієнт №$id"
            val item = card(); item.addView(title(name, 18f))
            item.addView(caption(if(draft.optBoolean("sync_blocked")) draft.optString("sync_error") else "Запис у роботі · не передано на сервер"))
            item.addView(secondary("Відкрити запис") { consultationDialog(id, name) }); body.addView(item)
        }
        mount(scroll(body))
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        java.io.File(cacheDir, "documents").deleteRecursively()
        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        if (prefs.getBoolean("keep_screen_on", false)) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        server = prefs.getString("server", "") ?: ""
        if (server.isNotBlank()) {
            try {
                server = normalize(server)
            } catch (_: Exception) {
                server = ""
                prefs.edit().remove("server").apply()
                Toast.makeText(this, "Збережена адреса сервера більше не відповідає політиці Lemvori Care. Підключіть сервер повторно.", Toast.LENGTH_LONG).show()
            }
        }
        if (Build.VERSION.SDK_INT >= 33) onBackInvokedDispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT) {
            handleBackNavigation()
        }
        val connectivity = getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
        networkCallback = object : android.net.ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: android.net.Network) { runOnUiThread { syncNow(); refreshAppointments() } }
        }
        connectivity.registerNetworkCallback(android.net.NetworkRequest.Builder().build(), networkCallback!!)
        if (intent?.data != null) {
            importServerConfig(intent.data!!)
        } else if (server.isBlank()) setupScreen() else restoreShiftSession()
    }

    private fun mount(content: View) {
        sceneEpoch++
        workflowHistoryRefresh = null
        pdfPreview?.close(); pdfPreview = null
        val shell = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(bg)
            fitsSystemWindows = true
        }
        shell.setOnApplyWindowInsetsListener { view, insets ->
            view.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
            insets
        }
        statusView = null; syncTimestampView = null; workspaceTitle = null; pendingIndicators.clear()
        if(token.isNotBlank() && workspaceReady) {
            val header = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
                setBackgroundColor(MobileUi.panel); setPadding(dp(12), dp(4), dp(16), dp(4))
            }
            header.addView(android.widget.ImageButton(this).apply {
                setImageResource(R.drawable.ic_menu)
                imageTintList = android.content.res.ColorStateList.valueOf(ink)
                contentDescription = "Відкрити меню психолога"
                background = rounded(MobileUi.panel, 8)
                setOnClickListener {
                    val child = if(content is ScrollView && content.childCount > 0) content.getChildAt(0) else content
                    if(child.tag == "unsaved_form") AlertDialog.Builder(this@MainActivity).setTitle("Залишити форму?")
                        .setMessage("Незбережені зміни буде втрачено.").setNegativeButton("Продовжити", null)
                        .setPositiveButton("Залишити") { _, _ -> openMenu() }.show()
                    else openMenu()
                }
            }, LinearLayout.LayoutParams(dp(48), dp(48)))
            header.addView(TextView(this).apply {
                workspaceTitle = this
                text = "Lemvori Care"; textSize = 17f; setTextColor(ink)
                maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                setPadding(dp(6), 0, 0, 0); typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            }, LinearLayout.LayoutParams(0, -2, 1f))
            statusView = TextView(this).apply {
                textSize = 12f; gravity = Gravity.CENTER; maxLines = 1
                minHeight = dp(40); setPadding(dp(8), dp(6), dp(8), dp(6))
                background = rounded(MobileUi.soft, 8)
                setOnClickListener { syncScreen() }
            }
            header.addView(statusView, LinearLayout.LayoutParams(dp(94), dp(40)).apply { marginStart = dp(8) })
            shell.addView(header)
            shell.addView(View(this).apply { setBackgroundColor(line) }, LinearLayout.LayoutParams(-1, dp(1)))
            updateConnectionStatus()
        }
        shell.addView(content, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(shell)
        lightSystemBars(window)
    }

    private fun lightSystemBars(target: android.view.Window) {
        if(Build.VERSION.SDK_INT >= 30) target.insetsController?.setSystemBarsAppearance(
            android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS,
            android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS)
        else target.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
    }

    private fun mobileApi(): MobileApi = object : MobileApi {
        override fun call(method: String, path: String, body: JSONObject?, success: (Any) -> Unit, failure: (String) -> Unit) {
            apiAsync(method, path, body, onError = failure) { result ->
                if(method == "GET" && path.matches(Regex("/api/patients/[0-9]+")) && result is JSONObject) {
                    val patient = JSONObject(result.toString())
                    val history = patient.optJSONArray("consultations") ?: JSONArray()
                    val queue = offlineStore().queue()
                    for(i in queue.length()-1 downTo 0) {
                        val row = queue.getJSONObject(i); val payload = row.getJSONObject("payload")
                        if(payload.optLong("patient_id") != patient.optLong("id") || row.optString("state") == "reviewed") continue
                        val serverId = row.optLong("server_id")
                        if((0 until history.length()).any { history.getJSONObject(it).optString("client_key") == payload.optString("client_key") || (serverId > 0 && history.getJSONObject(it).optLong("id") == serverId) }) continue
                        val local = JSONObject(payload.toString()).put("created", payload.optString("consult_date"))
                            .put("psychologist", userName).put("sync_status", when(row.optString("state")) {
                                "sent" -> "Передано на сервер"; "blocked" -> "Не передано: " + row.optString("error"); else -> "Збережено на телефоні · очікує передавання"
                            })
                        history.put(local)
                    }
                    patient.put("consultations", history); success(patient)
                } else success(result)
            }
        }
    }

    private fun menuSections() = listOf(
        "Робота" to listOf("Активні консультації", "Повідомлення"),
        "Особисте" to listOf("Мій профіль", "Налаштування"),
        "Підключення" to listOf("Стан передавання", "Перепідключення", "Вийти")
    )
    private fun menuIcon(label: String) = when(label) {
        "Активні консультації", "Пацієнти", "Мій профіль" -> R.drawable.ic_patients
        "Архів зміни", "Документи пацієнтів" -> R.drawable.ic_reports
        "Повідомлення" -> R.drawable.ic_messages
        "Стан передавання" -> R.drawable.ic_unsent
        "Вийти" -> R.drawable.ic_logout
        else -> R.drawable.ic_settings
    }
    private fun navigateMenu(label: String) {
        when(label) {
            "Активні консультації" -> renderHomeScreen()
            "Архів зміни" -> renderHomeScreen("completed")
            "Повідомлення" -> messagesScreen()
            "Мій профіль" -> informationScreen()
            "Налаштування" -> settingsScreen()
            "Змінити пароль" -> passwordScreen()
            "Стан передавання" -> syncScreen()
            "Перепідключення" -> { syncNow(); refreshAppointments() }
            "Вийти" -> AlertDialog.Builder(this).setTitle("Вийти?")
                .setMessage("Збережені записи залишаться на телефоні. Непередані дані буде синхронізовано після наступного входу.")
                .setNegativeButton("Залишитися", null).setPositiveButton("Вийти") { _, _ -> logout() }.show()
        }
    }
    private fun openMenu() {
        sideMenu?.dismiss()
        val panel = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(MobileUi.panel) }
        val heading = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setBackgroundColor(bg); setPadding(dp(16), dp(18), dp(16), dp(12))
        }
        val identity = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        identity.addView(logo(44).apply { contentDescription = "Емблема Lemvori Care" }, LinearLayout.LayoutParams(dp(44), dp(44)).apply { marginEnd = dp(14) })
        identity.addView(title(userName, 20f), LinearLayout.LayoutParams(0, -2, 1f))
        heading.addView(identity)
        heading.addView(caption("Кабінет психолога"))
        panel.addView(heading)
        val rows = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(12), dp(8), dp(12), dp(12)) }
        val popup = android.widget.PopupWindow(panel, (resources.displayMetrics.widthPixels * 0.86f).toInt(), -1, true).apply {
            setBackgroundDrawable(android.graphics.drawable.ColorDrawable(MobileUi.panel)); elevation = dp(16).toFloat(); isOutsideTouchable = true
        }
        fun row(label: String, icon: Int, action: () -> Unit) {
            rows.addView(MobileUi.button(this, label) { popup.dismiss(); action() }.apply {
                textSize = 15f; gravity = Gravity.START or Gravity.CENTER_VERTICAL
                background = rounded(MobileUi.panel, 8)
                val image = getDrawable(icon)?.mutate(); image?.setTint(MobileUi.ink)
                image?.setBounds(0, 0, dp(24), dp(24)); setCompoundDrawables(image, null, null, null)
                compoundDrawablePadding = dp(12); minHeight = dp(48); minimumHeight = dp(48)
            })
        }
        menuSections().forEach { (section, labels) ->
            rows.addView(caption(section).apply { setPadding(dp(14), dp(12), dp(14), dp(4)) })
            labels.forEach { label -> row(label, menuIcon(label)) { navigateMenu(label) } }
        }
        panel.addView(scroll(rows), LinearLayout.LayoutParams(-1, 0, 1f))
        panel.addView(TextView(this).apply {
            text = "Lemvori Care ${BuildConfig.VERSION_NAME}"; textSize = 12f; setTextColor(muted)
            setPadding(dp(22), dp(12), dp(16), dp(18))
        }, LinearLayout.LayoutParams(-1, -2))
        sideMenu = popup
        popup.setOnDismissListener { if(sideMenu === popup) sideMenu = null }
        popup.showAtLocation(window.decorView, Gravity.TOP or Gravity.START, 0, 0)
    }

    private fun refreshStaffMessages() {
        if(token.isBlank() || offlineMode) return
        apiAsync("GET", "/api/staff/messages", onError = {}) { value ->
            val rows = value as JSONArray
            val unread = (0 until rows.length()).map { rows.getJSONObject(it) }.filter { it.isNull("read_at") }
            unread.filter { it.isNull("delivered_at") }.forEach { message ->
                apiAsync("POST", "/api/staff/messages/${message.optLong("id")}/delivered", JSONObject(), onError = {}) {}
            }
            if(unread.isNotEmpty()) StaffMessageNotifications.show(this, unread.size, offlineStore(), unread.maxOf { it.optLong("id") })
            else StaffMessageNotifications.clear(this)
        }
    }

    private fun messagesScreen() {
        selectedNavigation = "messages"; backAction = { homeScreen() }
        val body = root(); body.addView(topBar("Повідомлення", ::homeScreen))
        body.addView(title("Події прийомів", 18f))
        val workflow = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        body.addView(workflow)
        var workflowFingerprint = ""
        fun renderWorkflow() {
            val events = WorkflowNotifications.history(offlineStore())
            val fingerprint = events.toString()
            if(fingerprint == workflowFingerprint) return
            workflowFingerprint = fingerprint
            workflow.removeAllViews()
            if(events.length()==0) workflow.addView(caption("Нові записи, прибуття та зміни прийомів з’являться після синхронізації."))
            for(i in 0 until events.length()) {
                val event = events.getJSONObject(i)
                val row = card()
                row.addView(title(WorkflowNotifications.title(event.optString("kind")),16f))
                row.addView(caption(listOf(event.optString("start").takeIf { it.length>=16 }?.substring(11,16).orEmpty(),event.optString("room")).filter { it.isNotBlank() }.joinToString(" · ")))
                row.addView(caption(event.optString("created").replace('T',' ')))
                val patientId = event.optLong("patient_id")
                val appointmentId = event.optLong("appointment_id")
                if(event.optString("kind") == "patient.arrived" && event.optString("start").startsWith(currentShiftDate()) &&
                    patientId > 0 && appointmentId > 0) {
                    row.addView(secondary("Відкрити прийом") { visitDetailsScreen(patientId, appointmentId, "active") })
                }
                workflow.addView(row)
            }
        }
        body.addView(title("Від команди центру", 18f))
        val staff = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }; body.addView(staff)
        body.addView(title("Передавання записів", 18f))
        val queue = offlineStore().queue()
        val pending = (0 until queue.length()).map { queue.getJSONObject(it) }.filter { it.optString("state") in listOf("pending", "blocked") }
        if(pending.isEmpty()) body.addView(caption("Немає непереданих завершених консультацій."))
        pending.forEach { record ->
            val row = card(); row.addView(title(record.optString("patient_name"), 18f))
            row.addView(caption(if(record.optString("state") == "blocked") "Потрібна перевірка: " + record.optString("error") else "Запис очікує передавання на сервер"))
            row.addView(secondary("Переглянути стан передавання") { syncScreen() }); body.addView(row)
        }
        val drafts = DraftStore(this, server, userId)
        val unsent = drafts.patients().count { drafts.read(it)?.let { value -> !DraftSync.transferred(value) } ?: false }
        if(unsent > 0) body.addView(caption("Записів у роботі, що очікують передавання: $unsent"))
        body.addView(title("Нагадування", 18f))
        val notices = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }; body.addView(notices)
        mount(scroll(body))
        workflowHistoryRefresh = ::renderWorkflow
        renderWorkflow()
        refreshAppointments()
        apiAsync("GET", "/api/staff/messages", onError = { staff.addView(caption("Повідомлення недоступні без зв’язку із сервером.")) }) { value ->
            val rows = value as JSONArray
            if(rows.length() == 0) staff.addView(caption("Службових повідомлень поки немає."))
            for(i in 0 until rows.length()) {
                val message = rows.getJSONObject(i)
                val row = card(); row.addView(title(message.optString("sender"), 18f))
                row.addView(caption(message.optString("created").replace('T', ' ')))
                row.addView(caption(message.optString("body")))
                if(message.isNull("delivered_at")) apiAsync("POST", "/api/staff/messages/${message.optLong("id")}/delivered", JSONObject(), onError = {}) {}
                if(message.isNull("read_at")) {
                    val read = secondary("Підтвердити прочитання") {}
                    read.setOnClickListener {
                        read.isEnabled = false
                        apiAsync("POST", "/api/staff/messages/${message.optLong("id")}/read", JSONObject(), onError = { read.isEnabled = true; showError(it) }) {
                            read.text = "Прочитано"; StaffMessageNotifications.clear(this)
                        }
                    }
                    row.addView(read)
                } else row.addView(caption("✓ Прочитано"))
                staff.addView(row)
            }
        }
        apiAsync("GET", "/api/appointments?date=" + LocalDate.now(), onError = { notices.addView(caption("Нагадування поки недоступні. Перевірте підключення.")) }) { result ->
            val rows = result as JSONArray; var count = 0
            for(i in 0 until rows.length()) {
                val item = rows.getJSONObject(i)
                if(item.optString("status") !in listOf("scheduled", "confirmed")) continue
                val start = runCatching { java.time.LocalDateTime.parse(item.optString("start")) }.getOrNull() ?: continue
                val minutes = java.time.Duration.between(java.time.LocalDateTime.now(), start).toMinutes()
                if(minutes !in -15..30) continue
                val patients = item.optJSONArray("patients") ?: JSONArray()
                val unfinished = (0 until patients.length()).map { patients.getJSONObject(it) }.filter { patient ->
                    patient.optString("completed_at").isBlank() && !(0 until queue.length()).any { j ->
                        val record = queue.getJSONObject(j); val data = record.getJSONObject("payload")
                        data.optLong("appointment_id") == item.optLong("id") && data.optLong("patient_id") == patient.optLong("id") && record.optString("state") in listOf("pending", "blocked", "sent")
                    }
                }
                if(unfinished.isEmpty()) continue
                val row = card(); row.addView(title(if(minutes <= 0) "Час консультації" else "Консультація незабаром", 18f))
                row.addView(caption(item.optString("start").takeLast(5) + " · " + item.optString("room")))
                row.addView(caption(unfinished.joinToString(", ") { it.optString("name") }))
                row.addView(secondary("Відкрити активні") { renderHomeScreen() }); notices.addView(row); count++
            }
            if(count == 0) notices.addView(caption("Нових нагадувань немає."))
        }
    }

    private fun informationScreen() {
        selectedNavigation = "more"
        val body = root(); backAction = { renderHomeScreen() }; body.addView(topBar("Мій профіль", { renderHomeScreen() }))
        val cached = runCatching { JSONObject(prefs.getString("profile:$server:$userId", "{}")) }.getOrDefault(JSONObject())
        val account = card(); val name = title(userName,22f); account.addView(name)
        val number = caption("Працівник № " + cached.optString("staff_number", String.format(java.util.Locale.ROOT,"%04d",userId)))
        account.addView(number); val status = caption(if(cached.optBoolean("shift_bound")) "● На зміні" else "○ Поза зміною"); status.setTextColor(forest); account.addView(status)
        account.addView(secondary("Змінити пароль") { passwordScreen() }); body.addView(account)
        val connection = card(); connection.addView(title("Підключення",20f)); val serverLabel = title(cached.optString("server_name","Сервер центру"),18f); connection.addView(serverLabel)
        connection.addView(caption(server)); val connectionState=caption(if(offlineMode) "○ Офлайн" else "Перевіряємо підключення…");connection.addView(connectionState)
        val counters = PhoneNetworkStats.snapshot(this,server)
        connection.addView(caption("RX: ${counters.first} відповідей  ·  TX: ${counters.second} запитів"))
        connection.addView(caption("Помилки підключення та запитів: ${counters.third}")); connection.addView(secondary("Перевірити підключення") { informationScreen() }); body.addView(connection)
        val device = card(); device.addView(title("Пристрій",20f));device.addView(caption("Lemvori Care ${BuildConfig.VERSION_NAME}"))
        device.addView(caption((Build.MANUFACTURER + " " + Build.MODEL).trim()))
        device.addView(caption("ID: " + (Settings.Secure.getString(contentResolver,Settings.Secure.ANDROID_ID) ?: "Не визначено"))); body.addView(device)
        mount(scroll(body))
        apiAsync("GET","/api/me",onError={ connectionState.text="○ Сервер недоступний" }) { result ->
            val profile = result as JSONObject; connectionState.text="● Онлайн"; prefs.edit().putString("profile:$server:$userId",profile.toString()).apply()
            name.text=profile.optString("name",userName);number.text="Працівник № " + profile.optString("staff_number",String.format(java.util.Locale.ROOT,"%04d",userId))
            status.text=if(profile.optBoolean("shift_bound")) "● На зміні" else "○ Поза зміною";serverLabel.text=profile.optString("server_name","Сервер центру")
        }
    }

    private fun draftsScreen() {
        backAction = { renderHomeScreen() }; val body = root(); body.addView(topBar("Чернетки", { renderHomeScreen() }))
        body.addView(caption("Локальні зашифровані чернетки цього облікового запису та сервера.")); mount(scroll(body))
        apiAsync("GET", "/api/patients") { result ->
            val patients = result as JSONArray; val store = DraftStore(this, server, userId); var count = 0
            for (i in 0 until patients.length()) {
                val p = patients.getJSONObject(i); val id = p.getLong("id")
                try {
                    val draft = store.read(id) ?: continue; count++
                    val row = card(); row.addView(title(p.optString("name"), 18f))
                    row.addView(caption("Чернетка від ${draft.optString("consult_date")}"))
                    row.addView(secondary("Продовжити консультацію") { consultationDialog(id, p.optString("name")) })
                    body.addView(row); body.addView(spacer())
                } catch (_: Exception) { body.addView(caption("Не вдалося прочитати чернетку №$id. Вона не видалена.")) }
            }
            if (count == 0) body.addView(caption("Збережених локальних чернеток поки немає."))
        }
    }

    private fun previewDocument(document: NativeDocument, back: () -> Unit) {
        val session = token; val epoch = sceneEpoch
        Toast.makeText(this, "Готуємо PDF…", Toast.LENGTH_SHORT).show()
        io.execute {
            try {
                val file = NativePdf.create(this, document)
                runOnUiThread {
                    if (isDestroyed || token != session || sceneEpoch != epoch) { file.delete(); return@runOnUiThread }
                    val viewer = NativePdfPreview(this, file) { exportPdf(it) }
                    val body = root(); body.addView(topBar(document.title, back)); body.addView(viewer.view(document.title))
                    backAction = back; mount(scroll(body)); pdfPreview = viewer
                }
            } catch (error: Exception) { runOnUiThread { if(token == session && sceneEpoch == epoch) showError(error.message ?: "Не вдалося сформувати PDF") } }
        }
    }

    private fun exportPdf(file: java.io.File) {
        pendingPdf = file
        startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE); type = "application/pdf"; putExtra(Intent.EXTRA_TITLE, "Lemvori-Care-document.pdf")
        }, exportPdfRequest)
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private fun rounded(color: Int, radius: Int = 16, stroke: Int? = null): GradientDrawable =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(radius).toFloat()
            stroke?.let { setStroke(dp(1), it) }
        }


    private fun root(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setBackgroundColor(bg)
        setPadding(dp(16), dp(16), dp(16), dp(24))
    }

    private fun logo(size: Int = 82): ImageView = ImageView(this).apply {
        setImageResource(R.drawable.solvia_icon)
        adjustViewBounds = true
        scaleType = ImageView.ScaleType.FIT_CENTER
        layoutParams = LinearLayout.LayoutParams(dp(size), dp(size)).apply { bottomMargin = dp(12) }
    }

    private fun title(value: String, size: Float = 28f): TextView = TextView(this).apply {
        text = value
        textSize = size * MobileUi.textScale(this@MainActivity)
        setTextColor(ink)
        typeface = Typeface.create("sans-serif", Typeface.BOLD)
        setPadding(0, dp(4), 0, dp(8))
    }

    private fun caption(value: String): TextView = TextView(this).apply {
        text = value
        textSize = 14f * MobileUi.textScale(this@MainActivity)
        typeface = Typeface.create("sans-serif",Typeface.NORMAL)
        setTextColor(muted)
        setPadding(0, 0, 0, dp(8))
    }

    private fun edit(hintText: String, password: Boolean = false): EditText = EditText(this).apply {
        setSelectAllOnFocus(prefs.getBoolean("select_all", false))
        hint = hintText
        textSize = 16f
        setTextColor(ink)
        setHintTextColor(Color.GRAY)
        setPadding(dp(14), dp(13), dp(14), dp(13))
        if (password) inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        MobileUi.input(this)
    }

    private fun Button.minimalIcon(label: String, color: Int) {
        val icon = when {
            label.startsWith("+") -> R.drawable.ic_plus
            label.contains("Вийти", true) -> R.drawable.ic_logout
            label.contains("Налаштування", true) -> R.drawable.ic_settings
            label.contains("Супервіз", true) -> R.drawable.ic_supervisions
            label.contains("Календар", true) -> R.drawable.ic_calendar
            label.contains("Пацієнт", true) -> R.drawable.ic_patients
            label.contains("Статист", true) || label.contains("Звіт", true) -> R.drawable.ic_reports
            else -> null
        }
        if (icon != null) {
            val drawable = getDrawable(icon)?.mutate()
            drawable?.setTint(color)
            drawable?.setBounds(0, 0, dp(20), dp(20))
            setCompoundDrawablesRelative(drawable, null, null, null)
            compoundDrawablePadding = dp(8)
            text = label.removePrefix("+").trim()
        }
    }

    private fun primary(label: String, action: () -> Unit): Button = MobileUi.button(this, label, primary = true, action = action).apply { minimalIcon(label, MobileUi.onAccent) }
    private fun secondary(label: String, action: () -> Unit): Button = MobileUi.button(this, label, action = action).apply { minimalIcon(label, MobileUi.buttonInk) }
    private fun card(): LinearLayout = MobileUi.card(this)

    private fun scroll(content: View): ScrollView = ScrollView(this).apply {
        isFillViewport = true
        addView(content)
    }

    private fun spacer(h: Int = 10): Space = Space(this).apply {
        layoutParams = LinearLayout.LayoutParams(1, dp(h))
    }

    private fun showError(message: String) {
        AlertDialog.Builder(this)
            .setTitle("Lemvori Care")
            .setMessage(message)
            .setPositiveButton("OK", null)
            .show()
    }

    private fun normalize(value: String): String {
        var raw = value.trim()
        require(raw.isNotBlank()) { "Вкажіть адресу сервера" }
        if (!raw.contains("://")) {
            val hostGuess = raw.substringBefore(':').trim()
            raw = if (isPrivateIpv4(hostGuess)) "http://$raw" else "https://$raw"
        }
        val uri = URI(raw)
        val scheme = uri.scheme?.lowercase()
        val host = uri.host ?: throw IllegalArgumentException("Не знайдено IP/host")
        require(scheme == "http" || scheme == "https") { "Підтримуються тільки HTTP/HTTPS адреси" }
        require(uri.userInfo == null && uri.query == null && uri.fragment == null)
        require(uri.path.isNullOrEmpty() || uri.path == "/")
        require(uri.port == -1 || uri.port in 1..65535)
        if (scheme == "http") {
            require(isPrivateIpv4(host)) { "HTTP дозволений тільки для приватної локальної IP-адреси центру" }
        }
        val port = when {
            uri.port != -1 -> uri.port
            scheme == "http" && isPrivateIpv4(host) -> 8765
            scheme == "https" && isPrivateIpv4(host) -> 8443
            else -> -1
        }
        return URI(scheme, null, host.lowercase(), port, null, null, null).toString().trimEnd('/')
    }

    private fun isPrivateIpv4(host: String): Boolean {
        val parts = host.split(".")
        if (parts.size != 4) return false
        val nums = parts.mapNotNull { it.toIntOrNull() }
        if (nums.size != 4 || nums.any { it !in 0..255 }) return false
        return nums[0] == 10 ||
            (nums[0] == 192 && nums[1] == 168) ||
            (nums[0] == 172 && nums[1] in 16..31)
    }

    private fun requestAt(base: String, method: String, path: String, body: JSONObject? = null, authToken: String = token): Any {
        PhoneNetworkStats.sent(this,base)
        if(path == "/api/login") {
            val expected = prefs.getString("server_id:$base", "").orEmpty()
            if(expected.isNotBlank()) {
                val health = requestAt(base, "GET", "/api/health", authToken = "") as JSONObject
                require(health.optString("server_id") == expected) { "Це інший сервер Lemvori Care. Отримайте правильний файл підключення." }
            }
        }
        val connection = URL(base + path).openConnection() as HttpURLConnection
        try {
        connection.instanceFollowRedirects = false
        connection.requestMethod = method
        connection.connectTimeout = 6000
        connection.readTimeout = 12000
        connection.setRequestProperty("Accept", "application/json")
        if (authToken.isNotBlank() && path != "/api/health" && path != "/api/login") connection.setRequestProperty("Authorization", "Bearer " + authToken)
        if (body != null) {
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
        }
        val code = connection.responseCode
        val stream = if (code in 200..299) connection.inputStream else connection.errorStream
        val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
        PhoneNetworkStats.received(this,base)
        val parsed: Any = if (text.isBlank()) JSONObject() else JSONTokener(text).nextValue()
        if (code !in 200..299) {
            val message = (parsed as? JSONObject)?.optString("error")?.takeIf { it.isNotBlank() }
                ?: "Помилка сервера $code"
            if(code==503)runOnUiThread { serviceStatus.check() }
            throw ApiError(code, message)
        }
        return parsed
        } catch(e: Exception) { PhoneNetworkStats.failed(this,base); throw e } finally { connection.disconnect() }
    }

    private fun request(method: String, path: String, body: JSONObject? = null): Any =
        requestAt(server, method, path, body)

    private fun apiAsync(method: String, path: String, body: JSONObject? = null, onError: ((String) -> Unit)? = null, ok: (Any) -> Unit) {
        val requestToken = token
        val requestServer = server
        val requestEpoch = sceneEpoch
        val requestUser = userId
        val store = if(requestToken.isNotBlank() && requestUser > 0) OfflineStore(this, requestServer, requestUser) else null
        io.execute {
            try {
                val result = if(offlineMode && method == "GET" && OfflineStore.cacheable(path) && store?.session() != null) {
                    store.cache(path) ?: requestAt(requestServer, method, path, body, requestToken)
                } else requestAt(requestServer, method, path, body, requestToken)
                if(!offlineMode && method == "GET" && OfflineStore.cacheable(path)) store?.saveCache(path, result)
                runOnUiThread { if (!isFinishing && !isDestroyed && token == requestToken && server == requestServer && sceneEpoch == requestEpoch) {
                    if(offlineMode && method == "GET" && OfflineStore.cacheable(path)) { lastCacheTime = store?.cacheTime(path) ?: 0; updateConnectionStatus() }
                    ok(result)
                } }
            } catch (e: Exception) {
                if(method == "GET" && store != null && OfflineStore.cacheable(path) && unavailable(e) && store.session() != null) {
                    val cached = runCatching { store.cache(path) }.getOrNull()
                    if(cached != null) {
                        runOnUiThread {
                            if(!isDestroyed && token == requestToken && server == requestServer && sceneEpoch == requestEpoch) {
                                offlineMode = true; lastCacheTime = store.cacheTime(path); updateConnectionStatus(); ok(cached)
                            }
                        }
                        return@execute
                    }
                }
                if(e is ApiError && e.status in listOf(403,404)) store?.forgetCache(path)
                runOnUiThread {
                    if (isFinishing || isDestroyed || token != requestToken || server != requestServer || sceneEpoch != requestEpoch) return@runOnUiThread
                    val message = e.message ?: "Помилка підключення"
                    if (e is ApiError && e.status == 401 && requestToken.isNotBlank()) {
                        consultationWindow?.dismiss(); consultationWindow = null
                        Toast.makeText(this, "Сесію завершено. Увійдіть знову.", Toast.LENGTH_LONG).show()
                        logout()
                    } else {
                        if (onError != null) onError(message) else showError(message)
                    }
                }
            }
        }
    }

    override fun onNewIntent(next: Intent) {
        super.onNewIntent(next); setIntent(next)
        if(next.getBooleanExtra("staff_messages", false) && token.isNotBlank()) { messagesScreen(); return }
        next.data?.let { uri ->
            if(token.isNotBlank()) Toast.makeText(this, "Для зміни сервера спочатку вийдіть із профілю.", Toast.LENGTH_LONG).show()
            else importServerConfig(uri)
        }
    }

    private fun openServerConfigFile() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        startActivityForResult(intent, openConfigRequest)
    }

    private fun configAddress(value: String): String {
        val validated = normalize(value)
        val supplied = URI(value.trim())
        // A file contains a URL, so preserve its standard port instead of guessing the LAN port.
        if(supplied.scheme != null && supplied.port == -1) {
            val scheme = supplied.scheme.lowercase()
            return URI(scheme, null, supplied.host.lowercase(), if(scheme == "https") 443 else 80, null, null, null).toString()
        }
        return validated
    }
    private fun rememberServer(candidate: String) {
        val previous = prefs.getString("server", "").orEmpty()
        if(previous.isNotBlank() && previous != candidate) {
            val uid = prefs.getLong("offline_user:$previous", 0)
            if(uid > 0) OfflineStore(this, previous, uid).revokeSession()
            AppointmentReminders.cancelScope(this, previous, uid); ShiftNotifications.clear(this)
        }
        server = candidate; prefs.edit().putString("server", candidate).apply()
    }
    private fun importServerConfig(uri: android.net.Uri) {
        io.execute {
            try {
                val text = contentResolver.openInputStream(uri)?.use { stream ->
                    val buffer = java.io.ByteArrayOutputStream(); val chunk = ByteArray(4096)
                    while(buffer.size() <= 65536) { val n = stream.read(chunk); if(n < 0) break; buffer.write(chunk, 0, n) }
                    val bytes = buffer.toByteArray()
                    require(bytes.size <= 65536) { "Файл підключення завеликий" }; String(bytes, Charsets.UTF_8)
                }
                    ?: throw IllegalStateException("Не вдалося прочитати файл")
                val json = JSONObject(text)
                require(json.optString("format") == "quremed.solvia.mobile") { "Це не файл підключення Lemvori Care" }

                val version = json.optInt("version", 1)
                require(version in 1..2) { "Оновіть Lemvori Care для цього формату підключення" }
                val expectedId = json.optString("server_id")
                if(version == 2) require(expectedId.matches(Regex("[a-f0-9]{64}"))) { "У файлі відсутній ідентифікатор сервера" }
                val preferred = json.optString("preferred", "https")
                val httpsSource = json.optString("https_url").ifBlank {
                    json.optString("api_url").takeIf { it.startsWith("https://", true) }.orEmpty()
                }
                val httpSource = json.optString("http_url").ifBlank {
                    json.optString("api_url").takeIf { it.startsWith("http://", true) }.orEmpty()
                }
                val firstSource = if (preferred == "http" && httpSource.isNotBlank()) httpSource
                    else httpsSource.ifBlank { json.optString("api_url").ifBlank { httpSource } }
                val candidate = configAddress(firstSource)
                if(version == 2) require(candidate.startsWith("https://")) { "Профіль центру потребує HTTPS" }

                try {
                    val health = requestAt(candidate, "GET", "/api/health", authToken = "") as JSONObject
                    require(health.optBoolean("ok")) { "Сервер не підтвердив готовність" }
                    if(expectedId.isNotBlank()) require(health.optString("server_id") == expectedId) { "Файл належить іншому серверу Lemvori Care" }
                    runOnUiThread {
                        if(isDestroyed || token.isNotBlank()) return@runOnUiThread
                        prefs.edit().putString("server_id:$candidate", expectedId).apply()
                        rememberServer(candidate)
                        Toast.makeText(this, "Сервер Lemvori Care підключено: $server", Toast.LENGTH_LONG).show()
                        loginScreen()
                    }
                } catch (primary: Exception) {
                    if (version == 1 && candidate.startsWith("https://", true) && httpSource.isNotBlank()) {
                        val localHttp = configAddress(httpSource)
                        val health = requestAt(localHttp, "GET", "/api/health", authToken = "") as JSONObject
                        require(health.optBoolean("ok")) { "Локальний HTTP сервер не готовий" }
                        if(expectedId.isNotBlank()) require(health.optString("server_id") == expectedId) { "Файл належить іншому серверу Lemvori Care" }
                        runOnUiThread {
                            if(isDestroyed || token.isNotBlank()) return@runOnUiThread
                            AlertDialog.Builder(this)
                                .setTitle("Доступний локальний HTTP")
                                .setMessage("HTTPS не вдалося відкрити, але сервер доступний через $localHttp. Використовувати HTTP лише у приватній Wi-Fi/LAN мережі центру? Для VPS та інтернету використовуйте HTTPS.")
                                .setNegativeButton("Ні") { _, _ -> setupScreen() }
                                .setPositiveButton("Підключити локально") { _, _ ->
                                    if(token.isBlank()) {
                                        prefs.edit().putString("server_id:$localHttp", expectedId).apply()
                                        rememberServer(localHttp)
                                        Toast.makeText(this, "Підключено локально: $server", Toast.LENGTH_LONG).show()
                                        loginScreen()
                                    }
                                }
                                .show()
                        }
                    } else throw primary
                }
            } catch (e: Exception) {
                runOnUiThread {
                    if(isDestroyed || token.isNotBlank()) return@runOnUiThread
                    if(server.isBlank()) setupScreen() else loginScreen()
                    showError("Не вдалося імпортувати підключення: " + (e.message ?: "невідома помилка"))
                }
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if(requestCode == 4201) {
            if(resultCode == RESULT_OK) {
                @Suppress("DEPRECATION") val uri = data?.getParcelableExtra<android.net.Uri>(android.media.RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
                prefs.edit().putString("consultation_ringtone",uri?.toString() ?: "").apply();AppointmentReminders.channel(this)
                Toast.makeText(this,"Мелодію збережено",Toast.LENGTH_SHORT).show(); settingsDetailsScreen("Оповіщення")
            }
            return
        }
        if(requestCode == offlineUnlockRequest) {
            val session = pendingOfflineSession; pendingOfflineSession = null
            if(resultCode == RESULT_OK && session != null) {
                val user = session.getJSONObject("user")
                val store = OfflineStore(this, server, user.getLong("id"))
                if(store.session() == null) { showError("Офлайн-доступ закінчився. Увійдіть із сервером."); return }
                token = session.getString("token"); role = "psychologist"; userId = user.getLong("id"); userName = user.getString("name")
                offlineMode = true; OfflineSyncJob.schedule(this, server, userId); renderHomeScreen(); syncNow()
            }
            return
        }
        if (requestCode == exportPdfRequest) {
            val file = pendingPdf; pendingPdf = null
            if (resultCode == RESULT_OK && data?.data != null && file != null && token.isNotBlank()) {
                val uri = data.data!!
                io.execute {
                    try {
                        contentResolver.openOutputStream(uri)?.use { output -> file.inputStream().use { it.copyTo(output) } }
                            ?: throw IllegalStateException("Не вдалося відкрити файл")
                        runOnUiThread { Toast.makeText(this, "PDF збережено", Toast.LENGTH_LONG).show() }
                    } catch (error: Exception) { runOnUiThread { showError(error.message ?: "Помилка збереження PDF") } }
                }
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == openConfigRequest && resultCode == RESULT_OK && data?.data != null) {
            importServerConfig(data.data!!)
        }
    }

    private fun setupScreen() {
        backAction = if (server.isBlank()) null else ::loginScreen
        val body = root()
        val extraPadding = ((resources.configuration.screenWidthDp - 680) / 2).coerceAtLeast(0)
        body.setPadding(dp(16 + extraPadding), dp(20), dp(16 + extraPadding), dp(24))
        body.addView(logo(48))
        body.addView(title("Підключення до центру", 26f))
        body.addView(caption("Підключіться до Wi-Fi центру. Для першого входу отримайте сертифікат CA та файл підключення в адміністратора."))

        val trustCard = card()
        trustCard.addView(title("1. Захищене з’єднання", 18f))
        trustCard.addView(caption("Збережіть отриманий .crt або .cer на телефоні. Звірте SHA-256 з адміністратором. У налаштуваннях безпеки виберіть встановлення сертифіката CA, а не VPN чи Wi-Fi. Приватний ключ не потрібен."))
        trustCard.addView(secondary("Відкрити налаштування безпеки") {
            try { startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)) }
            catch (_: android.content.ActivityNotFoundException) {
                showError("Відкрийте системні налаштування → Безпека → Сертифікати → Встановити CA.")
            }
        })
        body.addView(trustCard)

        val importCard = card()
        val address = edit("https://192.168.1.10:8443").apply {
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            setText(server.takeIf { it.startsWith("https://") }.orEmpty())
        }
        val feedback = caption("").apply { visibility = View.GONE }
        val importFile = secondary("Відкрити файл підключення") { openServerConfigFile() }
        val connect = primary("Підключити сервер") {}
        connect.setOnClickListener {
            val input = address.text.toString().trim()
            val origin = if (Regex("[0-9.]+").matches(input)) "https://$input:8443" else input
            val candidate = runCatching {
                require(origin.startsWith("https://", ignoreCase = true)) { "Вкажіть HTTPS-адресу або IPv4 сервера." }
                configAddress(origin)
            }.getOrElse {
                feedback.text = it.message ?: "Перевірте адресу сервера."
                feedback.visibility = View.VISIBLE
                return@setOnClickListener
            }
            address.isEnabled = false
            connect.isEnabled = false
            importFile.isEnabled = false
            feedback.text = "Перевіряємо HTTPS-з’єднання…"
            feedback.visibility = View.VISIBLE
            io.execute {
                val result = runCatching {
                    val health = requestAt(candidate, "GET", "/api/health", authToken = "") as JSONObject
                    val serverId = health.optString("server_id")
                    require(health.optBoolean("ok") && serverId.matches(Regex("[0-9a-f]{64}"))) { "Сервер не підтвердив готовність." }
                    val expectedId = prefs.getString("server_id:$candidate", "").orEmpty()
                    require(expectedId.isBlank() || expectedId == serverId) { "Ідентифікатор сервера змінився. Зверніться до адміністратора." }
                    serverId
                }
                runOnUiThread {
                    if (isDestroyed || token.isNotBlank() || !body.isAttachedToWindow) return@runOnUiThread
                    address.isEnabled = true
                    connect.isEnabled = true
                    importFile.isEnabled = true
                    result.onSuccess { id ->
                        prefs.edit().putString("server_id:$candidate", id).apply()
                        rememberServer(candidate)
                        loginScreen()
                    }.onFailure {
                        feedback.text = if (it is javax.net.ssl.SSLException)
                            "HTTPS не підтверджено. Звірте адресу та встановіть сертифікат центру."
                        else it.message ?: "Підключення не вдалося."
                    }
                }
            }
        }
        importCard.addView(title("2. Сервер центру", 18f))
        importCard.addView(importFile)
        importCard.addView(caption("Або введіть HTTPS-адресу вручну"))
        importCard.addView(address)
        importCard.addView(connect)
        importCard.addView(feedback)
        body.addView(importCard)
        body.addView(caption("Lemvori Care ${BuildConfig.VERSION_NAME}"))

        mount(scroll(body))
    }

    private fun restoreShiftSession() {
        val uid = prefs.getLong("offline_user:$server", 0)
        val store = OfflineStore(this, server, uid)
        val saved = runCatching { store.session() }.getOrNull()
        val cachedUser = saved?.optJSONObject("user")
        if(saved == null || cachedUser == null || !cachedUser.optBoolean("shift_bound")) { loginScreen(); return }
        val body = root(); body.addView(logo(64)); body.addView(title("Відновлюємо вашу зміну…", 20f)); mount(scroll(body))
        val savedToken = saved.optString("token"); val base = server
        io.execute {
            try {
                val user = requestAt(base, "GET", "/api/me", null, savedToken) as JSONObject
                runOnUiThread {
                    if(isDestroyed || server != base) return@runOnUiThread
                    if(!user.optBoolean("shift_bound") || user.optString("role") != "psychologist") { store.revokeSession(); loginScreen() }
                    else acceptLogin(JSONObject().put("user",user).put("token",savedToken))
                }
            } catch(e: Exception) {
                runOnUiThread {
                    if(isDestroyed || server != base) return@runOnUiThread
                    if(unavailable(e) && cachedUser.optString("shift_date") in listOf(LocalDate.now().toString(),LocalDate.now().minusDays(1).toString())) {
                        token = savedToken; role = "psychologist"; userId = uid; userName = cachedUser.optString("name"); offlineMode = true
                        renderHomeScreen()
                    } else { if(e is ApiError && e.status == 401) store.revokeSession(); loginScreen() }
                }
            }
        }
    }

    private fun loginScreen() {
        backAction = null
        val body = root().apply {
            setPadding(dp(20), dp(28), dp(20), dp(20))
        }
        val brand = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        brand.addView(logo(40), LinearLayout.LayoutParams(dp(40), dp(40)).apply { marginEnd = dp(10) })
        brand.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(title("Lemvori Care", 25f).apply { setPadding(0, 0, 0, 0) })
            addView(caption("Кабінет психолога").apply { setPadding(0, 0, 0, 0) })
        }, LinearLayout.LayoutParams(0, -2, 1f))
        body.addView(brand); body.addView(spacer(18))
        val form = card()
        val login = android.widget.AutoCompleteTextView(this).apply {
            hint = "Ваш логін"
            MobileUi.input(this)
            inputType = InputType.TYPE_CLASS_TEXT; threshold = 0
            val history = runCatching { JSONArray(prefs.getString("login_history:$server", "[]")) }.getOrDefault(JSONArray())
            setAdapter(ArrayAdapter(this@MainActivity, android.R.layout.simple_dropdown_item_1line, (0 until history.length()).map { history.getString(it) }))
            setText(prefs.getString("last_login:$server", ""),false); setOnClickListener { (adapter as android.widget.ArrayAdapter<*>).filter.filter(null) { showDropDown() } }
            isSingleLine = true; imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_NEXT
            setAutofillHints(View.AUTOFILL_HINT_USERNAME)
        }
        val password = edit("Пароль", true).apply {
            isSingleLine = true; imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_DONE
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO; isSaveEnabled = false; setText("")
        }
        form.addView(caption("Логін")); form.addView(login)
        form.addView(caption("Пароль")); form.addView(password)
        val error = caption("").apply { visibility = View.GONE; setTextColor(Color.rgb(152,61,53)) }
        form.addView(error)
        var signingIn = false
        var submit: Button? = null
        submit = primary("Увійти") {
            if(!signingIn) {
                if(login.text.isBlank() || password.text.isBlank()) {
                    error.text = "Введіть логін і пароль."; error.visibility = View.VISIBLE
                } else {
                    signingIn = true; submit?.isEnabled = false; error.visibility = View.GONE
                    val payload = JSONObject().put("login", login.text.toString().trim()).put("password", password.text.toString())
                        .put("platform", "Android").put("device_id", Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: "")
                        .put("device_name", (Build.MANUFACTURER + " " + Build.MODEL).trim())
                    apiAsync("POST", "/api/login", payload, onError = {
                        signingIn = false; submit?.isEnabled = true; error.text = it; error.visibility = View.VISIBLE
                    }) { result ->
                        val value = login.text.toString().trim()
                        val existing = runCatching { JSONArray(prefs.getString("login_history:$server", "[]")) }.getOrDefault(JSONArray())
                        val names = listOf(value) + (0 until existing.length()).map { existing.getString(it) }.filter { it != value }
                        prefs.edit().putString("last_login:$server",value).putString("login_history:$server",JSONArray(names.take(20)).toString()).apply()
                        signingIn = false; submit?.isEnabled = true; acceptLogin(result as JSONObject)
                    }
                }
            }
        }
        password.setOnEditorActionListener { _, action, _ ->
            if(action == android.view.inputmethod.EditorInfo.IME_ACTION_DONE) { submit?.performClick(); true } else false
        }
        form.addView(submit); body.addView(form)
        body.addView(caption("Підключення до сервера").apply {
            gravity = Gravity.CENTER
            minHeight = dp(48)
            setTextColor(MobileUi.accent)
            isFocusable = true
            setOnClickListener { setupScreen() }
        })
        body.addView(caption("Lemvori Care ${BuildConfig.VERSION_NAME}").apply { gravity = Gravity.CENTER })
        mount(scroll(body))
    }

    private fun acceptLogin(response: JSONObject) {
        val user = response.getJSONObject("user")
        val receivedToken = response.getString("token")
        if (user.optString("role") != "psychologist") {
            val base = server
            io.execute { try { requestAt(base, "POST", "/api/logout", JSONObject(), receivedToken) } catch (_: Exception) { } }
            token = ""; role = ""; userId = 0; workspaceReady = false
            showError("Цей мобільний застосунок призначений тільки для психологів. Для адміністрації використовуйте програму центру.")
            return
        }
        token = receivedToken; role = "psychologist"; userName = user.getString("name"); userId = user.getLong("id")
        prefs.edit().putString("profile:$server:$userId",user.toString()).apply()
        offlineMode = false
        offlineStore().saveSession(user, token)
        prefs.edit().putLong("offline_user:$server", userId).apply()
        OfflineSyncJob.schedule(this, server, userId)
        if(intent.getBooleanExtra("staff_messages", false)) { intent.removeExtra("staff_messages"); messagesScreen() } else homeScreen()
        updates.check()
        AppointmentReminders.channel(this)
        if(Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 4200)
        refreshAppointments()
        syncNow(refresh = false)
        val base = server; val auth = token; val store = offlineStore()
        prepareOfflineCache(base, auth, store)
    }

    private fun homeScreen() {
        selectedNavigation = "home"
        workspaceReady = false
        backAction = null
        val checking = root()
        checking.addView(title("Lemvori Care " + BuildConfig.VERSION_NAME, 20f))
        checking.addView(caption("Перевіряємо відкриття зміни…"))
        mount(scroll(checking))
        apiAsync("GET", "/api/shift-day") { result ->
            val shift = result as JSONObject
            if (shift.optBoolean("open", false)) {
                apiAsync("GET","/api/me") { data ->
                    val profile=data as JSONObject
                    offlineStore().saveSession(profile,token);prefs.edit().putString("profile:$server:$userId",profile.toString()).apply()
                    renderHomeScreen()
                }
            }
            else renderShiftGate(shift)
        }
    }

    private fun renderShiftGate(shift: JSONObject) {
        workspaceReady=false;homeAppointmentsRefresh=null;selectedNavigation="home"
        val body = root(); body.addView(title("Зміна ще не відкрита"))
        body.addView(caption("Дата: " + shift.optString("shift_date", LocalDate.now().toString())))
        body.addView(caption("Адміністратор має відкрити зміну в програмі центру."))
        body.addView(secondary("Перевірити ще раз") { homeScreen() }); body.addView(secondary("Вийти") { logout() })
        mount(scroll(body))
    }

    private fun currentShiftDate(): String {
        val profile = runCatching { JSONObject(prefs.getString("profile:$server:$userId", "{}")) }.getOrDefault(JSONObject())
        val day = profile.optString("shift_date")
        val shift=offlineStore().cache("/api/shift-day") as? JSONObject
        return ShiftDate.active(day,shift?.optString("shift_date"),shift?.optBoolean("open")==true)
    }

    private fun renderHomeScreen(initialTab: String = "active") {
        homeAppointmentsRefresh = null
        workspaceReady = true; selectedNavigation = if(initialTab == "completed") "archive" else "home"; backAction = null
        val body = root()
        val pageTitle = title(if(initialTab == "completed") "Архів зміни" else "Активні консультації", 26f)
        pageTitle.visibility = View.GONE
        body.addView(pageTitle)

        val tabs = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        body.addView(tabs)
        appointmentErrorView=caption("Отримуємо актуальний список прийомів…").apply { tag="appointment_receive_status" };body.addView(appointmentErrorView)
        val today = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }; body.addView(today)
        val homeScroll = scroll(body)
        homeScroll.setOnTouchListener(object : View.OnTouchListener {
            private var down = 0f
            override fun onTouch(v: View, event: android.view.MotionEvent): Boolean {
                if(event.actionMasked == android.view.MotionEvent.ACTION_DOWN) down = event.y
                if(event.actionMasked == android.view.MotionEvent.ACTION_UP && homeScroll.scrollY == 0 && event.y-down > dp(100)) refreshAppointments()
                return false
            }
        })
        mount(homeScroll)
        fun showAppointments(value: JSONArray) {
            appointmentErrorView?.apply { text="";visibility=View.GONE }
            var entries = value
            val visits = mutableListOf<Pair<JSONObject, JSONObject>>()
            for(i in 0 until entries.length()) {
                val item = entries.getJSONObject(i)
                val patients = item.optJSONArray("patients") ?: JSONArray()
                for(j in 0 until patients.length()) visits.add(item to patients.getJSONObject(j))
            }
            var localStates = VisitState.localStates(offlineStore().queue())
            fun localState(item: JSONObject, patient: JSONObject): String =
                localStates[item.optLong("id") to patient.optLong("id")] ?: ""
            fun completed(item: JSONObject, patient: JSONObject) = patient.optString("visit_status").isBlank() && VisitState.completed(patient.optString("completed_at"), item.optString("status"), localState(item, patient))
            fun active(item: JSONObject, patient: JSONObject) = patient.optString("visit_status").isBlank() && !completed(item,patient) && item.optString("status") in listOf("scheduled", "confirmed")
            fun render(tab: String) {
                selectedNavigation = if(tab == "completed") "archive" else "home"
                pageTitle.text = if(tab == "completed") "Архів зміни" else "Активні консультації"
                workspaceTitle?.text = "Lemvori Care · " + LocalDate.parse(currentShiftDate()).format(java.time.format.DateTimeFormatter.ofPattern("dd.MM"))
                pendingIndicators.clear()
                val scrollPosition = homeScroll.scrollY
                tabs.removeAllViews(); today.removeAllViews()
                val completedCount = visits.count { completed(it.first,it.second) }
                listOf("active" to "Активні", "completed" to "Архів").forEach { (key,label) ->
                    tabs.addView(MobileUi.button(this,label,selected=tab==key) { render(key) }.apply {
                        isSelected = tab == key
                    }, LinearLayout.LayoutParams(0,-2,1f).apply { marginEnd=dp(6); bottomMargin=dp(10) })
                }
                if(tab=="completed") today.addView(caption("Проконсультовані за цю зміну. Значок збоку означає, що запис ще не передано."))
                val visible = visits.filter { if(tab=="completed") completed(it.first,it.second) else active(it.first,it.second) }
                if(visible.isEmpty()) {
                    val empty = card()
                    empty.addView(title(if(tab == "completed") "Завершених консультацій ще немає" else if(completedCount>0) "Усі консультації завершено" else "На сьогодні консультацій немає", 20f))
                    empty.addView(caption(if(tab == "completed") "Після завершення консультації запис з’явиться тут." else "Нові прийоми, призначені вам реєстратурою, з’являться в цьому списку."))
                    today.addView(empty)
                }
                for((item,patient) in visible) {
                    val row = card()
                    val state = localState(item, patient)
                    val draft = DraftStore(this, server, userId).read(patient.optLong("id"))
                    val pending = state in listOf("pending", "blocked") || (state.isBlank() && draft != null && draft.optLong("appointment_id") == item.optLong("id") && !DraftSync.transferred(draft))
                    val heading = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
                    heading.addView(title(item.optString("start").takeLast(5),18f).apply {
                        gravity = Gravity.CENTER; background = rounded(forestSoft,12); setTextColor(forest)
                    }, LinearLayout.LayoutParams(dp(68),dp(58)).apply { rightMargin = dp(10) })
                    heading.addView(title(patient.optString("name"),20f), LinearLayout.LayoutParams(0, -2, 1f))
                    val indicator = unsentIcon().apply {
                        visibility = if(pending) View.VISIBLE else View.GONE
                        tag = "unsent:${patient.optLong("id")}:${item.optLong("id")}"
                        setOnClickListener { syncScreen() }
                    }
                    pendingIndicators.add(indicator to { val rows = offlineStore().queue()
                        val record = (0 until rows.length()).map { rows.getJSONObject(it) }.lastOrNull {
                            val payload = it.getJSONObject("payload")
                            payload.optLong("patient_id") == patient.optLong("id") && payload.optLong("appointment_id") == item.optLong("id") && it.optString("state") != "reviewed"
                        }
                        if(record != null) record.optString("state") in listOf("pending", "blocked")
                        else DraftStore(this, server, userId).read(patient.optLong("id"))?.let { it.optLong("appointment_id") == item.optLong("id") && !DraftSync.transferred(it) } ?: false
                    })
                    heading.addView(indicator, LinearLayout.LayoutParams(dp(48), dp(48))); row.addView(heading)
                    row.addView(caption("№ " + patient.optString("patient_no", "—") + " · " + item.optString("start").takeLast(5) + " — " + item.optString("end").takeLast(5)))
                    row.addView(caption("Кабінет: " + item.optString("room")))
                    row.addView(caption(when {
                        patient.optString("completed_at").isNotBlank() -> "Передано на сервер · " + patient.optString("completed_at").substringAfter('T').take(5)
                        state=="blocked" -> "Потрібна перевірка синхронізації"
                        state=="pending" -> "Збережено на телефоні · очікує передавання"
                        state=="sent" -> "Передано на сервер"
                        patient.optString("started_at").isNotBlank() -> "● Консультація триває"
                        patient.optString("arrived_at").isNotBlank() -> "✓ Пацієнт прибув"
                        else -> "○ Очікуємо прибуття"
                    }).apply {setTextColor(if(state=="blocked") Color.rgb(152,61,53) else if(completed(item,patient)&&state!="pending") Color.rgb(45,109,76) else forest)})
                    if(active(item,patient) && patient.optString("arrived_at").isBlank()) {
                        lateinit var arrived: Button
                        arrived = primary("Пацієнт прибув") {
                            arrived.isEnabled = false
                            apiAsync("POST", "/api/appointments/${item.optLong("id")}/arrival", JSONObject().put("patient_id", patient.optLong("id")), onError = { message -> arrived.isEnabled = true; showError(message) }) { value ->
                                patient.put("arrived_at", (value as JSONObject).optString("arrived_at", java.time.LocalDateTime.now().toString()))
                                offlineStore().saveCache("/api/appointments?date=" + LocalDate.parse(currentShiftDate()), entries)
                                render(tab); refreshAppointments()
                            }
                        }
                        row.addView(arrived)
                    }
                    if(active(item,patient) && state.isBlank() && patient.optString("arrived_at").isNotBlank()) row.addView(primary(if(draft != null) "Продовжити консультацію" else "Почати консультацію") {
                        consultationDialog(patient.getLong("id"),patient.optString("name"),item.getLong("id"))
                    })
                    if(state in listOf("pending","blocked")) row.addView(secondary("Синхронізація") { syncScreen() })
                    row.addView(secondary(if(tab == "completed") "Переглянути запис" else "Деталі прийому") { visitDetailsScreen(patient.getLong("id"), item.getLong("id"), tab) })
                    today.addView(row)
                }
                val lastSync=(offlineStore().cache("/local/sync-status") as? JSONObject)?.optString("server_time").orEmpty()
                syncTimestampView=caption(if(lastSync.isBlank()) "" else "Остання синхронізація: "+lastSync.replace('T',' ')).apply { visibility = if(lastSync.isBlank()) View.GONE else View.VISIBLE };today.addView(syncTimestampView)
                homeScroll.post {homeScroll.scrollTo(0,scrollPosition)}
            }
            AppointmentReminders.refreshFromCache(this, server, userId)
            render(initialTab)
            var fingerprint = entries.toString()
            homeAppointmentsRefresh = { updated ->
                appointmentErrorView?.apply { text="";visibility=View.GONE }
                val fresh = updated.toString()
                val nextLocalStates = VisitState.localStates(offlineStore().queue())
                if(fresh != fingerprint || nextLocalStates != localStates) {
                    localStates = nextLocalStates
                    fingerprint = fresh; entries = updated; visits.clear()
                    for(i in 0 until updated.length()) {
                        val item = updated.getJSONObject(i); val patients = item.optJSONArray("patients") ?: JSONArray()
                        for(j in 0 until patients.length()) visits.add(item to patients.getJSONObject(j))
                    }
                    render(if(selectedNavigation == "archive") "completed" else "active")
                }
            }
        }
        val path="/api/appointments?date="+currentShiftDate()
        (offlineStore().cache(path) as? JSONArray)?.let { showAppointments(it) }
        if(role!="director") apiAsync("GET",path,onError={ message ->
            appointmentErrorView?.apply { text="Не вдалося отримати прийоми: $message. Повторюємо автоматично.";visibility=View.VISIBLE }
        }) { value ->
            val rows=value as JSONArray
            if(homeAppointmentsRefresh==null) showAppointments(rows) else homeAppointmentsRefresh?.invoke(rows)
        }
    }

    @Suppress("UNUSED_PARAMETER")
    private fun topBar(label: String, back: () -> Unit): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        addView(TextView(this@MainActivity).apply {
            text = label
            textSize = 20f
            setTextColor(ink)
            setPadding(dp(8), 0, 0, 0)
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
    }

    private fun visitDetailsScreen(patientId: Long, appointmentId: Long, from: String) {
        selectedNavigation = if(from == "completed") "archive" else "home"
        val back = { renderHomeScreen(from) }; backAction = back
        val body = root(); body.addView(topBar(if(from == "completed") "Запис консультації" else "Деталі прийому", back))
        val content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }; body.addView(content)
        mount(scroll(body))
        fun render(patient: JSONObject) {
            content.removeAllViews()
            val identity = card(); identity.addView(title(patient.optString("name"), 23f))
            identity.addView(caption("№ " + patient.optString("patient_no", "—")))
            for((key,label) in listOf("dob" to "Дата народження", "category" to "Категорія", "phone" to "Телефон"))
                if(patient.optString(key).isNotBlank()) identity.addView(caption(label + ": " + patient.optString(key)))
            content.addView(identity)
            val history = patient.optJSONArray("consultations") ?: JSONArray()
            val record = (0 until history.length()).map { history.getJSONObject(it) }.firstOrNull { it.optLong("appointment_id") == appointmentId }
            if(record != null) {
                if(record.optString("sync_status").isNotBlank()) content.addView(caption(record.optString("sync_status")))
                for((key,label) in listOf("request_text" to "Запит", "state_text" to "Скарги та стан", "note" to "Нотатка психолога",
                    "work_done" to "Проведена робота", "goals" to "Цілі", "result_text" to "Результат і динаміка", "recommendations" to "Рекомендації",
                    "homework" to "Домашнє завдання", "next_plan" to "Подальший план")) {
                    val value = record.optString(key)
                    if(value.isNotBlank()) {
                        val box = card(); box.addView(title(label, 17f)); box.addView(MobileUi.label(this, value).apply { setTextIsSelectable(true) }); content.addView(box)
                    }
                }
                val referrals = patient.optJSONArray("referrals") ?: JSONArray()
                val recordId = record.optLong("id")
                val referral = record.optJSONObject("referral") ?: (0 until referrals.length())
                    .map { referrals.getJSONObject(it) }
                    .firstOrNull { recordId > 0 && it.optLong("consultation_id") == recordId }
                referral?.let {
                    val box = card()
                    box.addView(title("Направлення", 17f))
                    for(key in listOf("destination_type", "destination_name", "reason")) {
                        val value = it.optString(key)
                        if(value.isNotBlank()) box.addView(MobileUi.label(this, value).apply { setTextIsSelectable(true) })
                    }
                    content.addView(box)
                }
                val amendments = record.optJSONArray("addenda") ?: JSONArray()
                for(i in 0 until amendments.length()) {
                    val a = amendments.getJSONObject(i);val box=card()
                    box.addView(title("Доповнення",17f));box.addView(caption(a.optString("author")+" · "+a.optString("created").replace('T',' ')))
                    box.addView(caption("Причина: "+a.optString("reason")));box.addView(MobileUi.label(this,a.optString("content")));content.addView(box)
                }
                if(record.optLong("id")>0 && !offlineMode) content.addView(secondary("Додати уточнення") {
                    val form=root();val reason=edit("Причина уточнення");val text=edit("Текст доповнення").apply {minLines=4}
                    form.addView(caption("Початковий запис залишиться без змін."));form.addView(reason);form.addView(text)
                    var key=java.util.UUID.randomUUID().toString();var sent=""
                    val dialog=AlertDialog.Builder(this).setTitle("Доповнення до консультації").setView(scroll(form)).setNegativeButton("Скасувати",null).setPositiveButton("Зберегти",null).create()
                    dialog.setOnShowListener {val save=dialog.getButton(AlertDialog.BUTTON_POSITIVE);save.setOnClickListener {
                        if(reason.text.isBlank()||text.text.isBlank()) {showError("Вкажіть причину та текст");return@setOnClickListener}
                        val signature=reason.text.toString()+"\u0000"+text.text.toString();if(sent!=signature){key=java.util.UUID.randomUUID().toString();sent=signature}
                        save.isEnabled=false
                        apiAsync("POST","/api/consultations/${record.optLong("id")}/addenda",JSONObject().put("reason",reason.text.toString()).put("content",text.text.toString()).put("client_key",key),onError={save.isEnabled=true;showError(it)}) {
                            dialog.dismiss();visitDetailsScreen(patientId,appointmentId,from)
                        }
                    }};dialog.show()
                })
            } else if(from == "completed") content.addView(caption("Оновіть передавання, якщо запис ще зберігається на телефоні."))
            content.addView(secondary("Цілі та попередні рекомендації") { progressScreen(patientId,patient.optString("name")) {visitDetailsScreen(patientId,appointmentId,from)} })
            if(from != "completed" && record == null)
                content.addView(primary("Почати консультацію") { consultationDialog(patientId, patient.optString("name"), appointmentId) })
        }
        val journal = offlineStore()
        val queue = journal.queue()
        val local = (0 until queue.length()).map { queue.getJSONObject(it) }.lastOrNull {
            val data = it.getJSONObject("payload")
            data.optLong("patient_id") == patientId && data.optLong("appointment_id") == appointmentId && it.optString("state") in listOf("pending", "blocked", "sent")
        }
        fun localCopy(): JSONObject {
            val record = JSONObject(local!!.getJSONObject("payload").toString())
                .put("sync_status", if(local.optString("state") == "sent") "Передано на сервер" else "Запис очікує передавання")
            return JSONObject().put("id",patientId).put("name",local.optString("patient_name"))
                .put("consultations",JSONArray().put(record))
        }
        val hasLocalRecord = from == "completed" && local != null && journal.session() != null
        if(hasLocalRecord && offlineMode) {
            render(localCopy()); return
        }
        mobileApi().call("GET", "/api/patients/$patientId", null, { result ->
            val patient = result as JSONObject
            val history = patient.optJSONArray("consultations") ?: JSONArray()
            val hasVisit = (0 until history.length()).any { history.getJSONObject(it).optLong("appointment_id") == appointmentId }
            if(hasLocalRecord && !hasVisit) render(localCopy()) else render(patient)
        }, { message ->
            if(hasLocalRecord) render(localCopy()) else content.addView(caption(message))
        })
    }

    private fun progressScreen(patientId: Long, name: String, back: () -> Unit) {
        val body=root();body.addView(topBar("Цілі та рекомендації",back));backAction=back;body.addView(title(name,22f));mount(scroll(body))
        val history=(offlineStore().cache("/api/patients/$patientId") as? JSONObject)?.optJSONArray("consultations") ?: JSONArray()
        if(history.length()>0) {
            val box=card();box.addView(title("Попередні рекомендації",18f))
            for(i in 0 until minOf(3,history.length())) {val c=history.getJSONObject(i);box.addView(caption(c.optString("created").replace('T',' ')))
                for((key,label) in listOf("goals" to "Цілі","recommendations" to "Рекомендації","homework" to "Домашнє завдання","next_plan" to "Подальший план")) if(c.optString(key).isNotBlank()) box.addView(MobileUi.label(this,label+": "+c.optString(key)))
            };body.addView(box)
        }
        mobileApi().call("GET","/api/patients/$patientId/progress",null,{value ->
            val rows=value as JSONArray
            if(rows.length()==0)body.addView(caption("Оцінок виконання цілей ще немає."))
            val labels=listOf("Заплановано","У роботі","Досягнуто","Призупинено")
            val values=listOf("planned","in_progress","achieved","paused")
            for(i in 0 until rows.length()) {val p=rows.getJSONObject(i);val box=card();box.addView(title(p.optString("goal"),18f));box.addView(caption(labels[values.indexOf(p.optString("status")).coerceAtLeast(0)]));box.addView(MobileUi.label(this,p.optString("observation")));box.addView(caption(p.optString("author")+" · "+p.optString("created").replace('T',' ')));body.addView(box)}
            val form=card();form.addView(title("Оцінити виконання",18f));val goal=edit("Ціль або рекомендація");val note=edit("Спостереження / виконання рекомендацій").apply{minLines=3}
            val status=Spinner(this).apply {adapter=ArrayAdapter(this@MainActivity,android.R.layout.simple_spinner_dropdown_item,labels);minimumHeight=dp(48)}
            form.addView(goal);form.addView(status);form.addView(note)
            lateinit var save:Button
            save=primary("Зберегти оцінку") {
                if(goal.text.isBlank())showError("Вкажіть ціль") else {save.isEnabled=false;apiAsync("POST","/api/patients/$patientId/progress",JSONObject().put("goal",goal.text.toString()).put("status",values[status.selectedItemPosition]).put("observation",note.text.toString()),onError={save.isEnabled=true;showError(it)}) {progressScreen(patientId,name,back)}}
            };form.addView(save);body.addView(form)
        },{body.addView(caption(it))})
    }

    private fun calendarScreen(date: String = LocalDate.now().toString()) {
        selectedNavigation = "calendar"
        backAction = { homeScreen() }
        val body = root()
        body.addView(topBar(if (role == "psychologist") "Мій календар" else "Календар центру", ::homeScreen))
        val dateInput = edit("Оберіть дату").apply {
            setText(date); isFocusable = false
            setOnClickListener {
                val current = runCatching { LocalDate.parse(text.toString()) }.getOrDefault(LocalDate.now())
                android.app.DatePickerDialog(this@MainActivity, { _, y, m, d -> calendarScreen(LocalDate.of(y, m + 1, d).toString()) },
                    current.year, current.monthValue - 1, current.dayOfMonth).show()
            }
        }
        body.addView(dateInput)
        val days = LinearLayout(this)
        days.addView(secondary("‹") { calendarScreen(LocalDate.parse(date).minusDays(1).toString()) }, LinearLayout.LayoutParams(0, dp(48), 1f))
        days.addView(secondary("Сьогодні") { calendarScreen() }, LinearLayout.LayoutParams(0, dp(48), 1f))
        days.addView(secondary("›") { calendarScreen(LocalDate.parse(date).plusDays(1).toString()) }, LinearLayout.LayoutParams(0, dp(48), 1f))
        body.addView(days)
        body.addView(spacer(12))
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        body.addView(list)
        mount(scroll(body))

        apiAsync("GET", "/api/appointments?date=" + date) { result ->
            list.removeAllViews()
            val rows = result as JSONArray
            if (rows.length() == 0) list.addView(caption("На цей день записів немає."))
            for (i in 0 until rows.length()) {
                val item = rows.getJSONObject(i)
                val patients = item.optJSONArray("patients") ?: JSONArray()
                val box = card()
                box.background = rounded(if (item.optString("status") == "completed") MobileUi.soft else MobileUi.panel, 17, line)
                box.addView(title(item.optString("start").takeLast(5) + " — " + item.optString("end").takeLast(5), 18f))
                box.addView(caption(
                    item.optString("psychologist") + " · " +
                    item.optString("room") + " · " +
                    statusLabel(item.optString("status"))
                ))
                if (item.optString("note").isNotBlank()) box.addView(caption("Примітка: " + item.optString("note")))
                for (j in 0 until patients.length()) {
                    val patient = patients.getJSONObject(j)
                    val patientId = patient.getLong("id")
                    val patientName = patient.getString("name")
                    box.addView(secondary(patientName + " →") { patientScreen(patientId) })
                }
                list.addView(box)
                list.addView(spacer(9))
            }
        }
    }

    private fun patientsScreen(status: String = "active", documentLibrary: Boolean = false) {
        selectedNavigation = "patients"
        backAction = { homeScreen() }
        val body = root()
        body.addView(title(if(documentLibrary) "Документи" else "Пацієнти", 28f))
        val search = edit("Пошук за №, ПІБ, телефоном, категорією")
        body.addView(search)
        val filters = LinearLayout(this)
        for ((key, label) in listOf("active" to "Активні", "completed" to "Завершені", "archived" to "Архів")) {
            filters.addView(MobileUi.button(this, label, selected = key == status) { patientsScreen(key, documentLibrary) }, LinearLayout.LayoutParams(0, dp(48), 1f))
        }
        body.addView(filters)
        if (documentLibrary) body.addView(caption("Оберіть пацієнта, щоб відкрити його документи."))
        body.addView(spacer())
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        body.addView(list)
        mount(scroll(body))

        apiAsync("GET", "/api/patients?status=" + status) { result ->
            val all = result as JSONArray

            fun render(query: String) {
                list.removeAllViews()
                for (i in 0 until all.length()) {
                    val patient = all.getJSONObject(i)
                    val hay = (
                        patient.optString("patient_no") + " " +
                        patient.optString("name") + " " +
                        patient.optString("phone") + " " +
                        patient.optString("category")
                    ).lowercase()
                    if (query.isNotBlank() && !hay.contains(query.lowercase())) continue
                    val patientId = patient.getLong("id")
                    val box = card()
                    box.background = rounded(MobileUi.panel, 17, line)
                    box.setOnClickListener { patientWorkspace(patientId, if(documentLibrary) "documents" else "summary") }
                    box.addView(caption("№" + patient.optString("patient_no", "—")))
                    box.addView(title(patient.optString("name"), 18f))
                    box.addView(caption(patient.optString("category") + " · " + patient.optString("phone")))
                    box.contentDescription = "Відкрити картку " + patient.optString("name")
                    box.isFocusable = true
                    list.addView(box)
                    list.addView(spacer(9))
                }
            }

            render("")
            if (all.length() == 0) list.addView(caption("У цій категорії пацієнтів поки немає."))
            search.addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                    render(s?.toString().orEmpty())
                }
                override fun afterTextChanged(s: Editable?) {}
            })
        }
    }

    private fun patientScreen(id: Long) = patientWorkspace(id)

    private fun patientWorkspace(id: Long, tab: String = "summary") {
        selectedNavigation = "patients"
        val workspace = PatientWorkspace(this, mobileApi(), role, server,
            { view, back -> backAction = back; mount(scroll(view)) },
            { patientsScreen() }, { patientId, name -> consultationDialog(patientId, name) },
            { document, back -> previewDocument(document, back) })
        workspace.open(id, tab)
    }

    private fun consultationDialog(patientId: Long, patientName: String) = consultationDialog(patientId, patientName, 0L)
    private fun consultationDialog(patientId: Long, patientName: String, preferredAppointment: Long) {
        if(consultationWindow?.isShowing == true) return
        if(preferredAppointment > 0) {
            val draft = try { DraftStore(this, server, userId).read(patientId) } catch (_: Exception) {
                showError("Не вдалося відкрити збережену чернетку"); return
            }
            if(draft != null && draft.optLong("appointment_id") != preferredAppointment) {
                AlertDialog.Builder(this).setTitle("Є чернетка іншого прийому")
                    .setMessage("Відкрийте попередню чернетку, щоб перевірити її перед початком нового прийому.")
                    .setNegativeButton("Скасувати", null)
                    .setPositiveButton("Відкрити чернетку") { _, _ -> consultationForm(patientId, patientName, 0L) }
                    .show()
                return
            }
        }
        if(preferredAppointment>0 && !offlineMode) {
            apiAsync("POST", "/api/appointments/$preferredAppointment/start", JSONObject().put("patient_id",patientId), onError={showError(it)}) {
                consultationForm(patientId,patientName,preferredAppointment)
            }
        } else consultationForm(patientId,patientName,preferredAppointment)
    }
    private fun consultationForm(patientId: Long, patientName: String, preferredAppointment: Long) {
        val journal = offlineStore()
        val draftStore = DraftStore(this, server, userId)
        val savedDraft = try { draftStore.read(patientId) } catch (_: Exception) {
            Toast.makeText(this, "Локальну чернетку не вдалося розшифрувати. Її не видалено; новий текст не перезапише її.", Toast.LENGTH_LONG).show(); return
        }
        val draftDate = savedDraft?.optString("consult_date")?.takeIf { it.isNotBlank() } ?: currentShiftDate()
        val clientKey = savedDraft?.optString("client_key")?.takeIf { it.isNotBlank() } ?: java.util.UUID.randomUUID().toString()
        apiAsync("GET", "/api/appointments?date=" + draftDate) { result ->
            if(consultationWindow?.isShowing == true) return@apiAsync
            val apps = result as JSONArray
            val eligible = mutableListOf<JSONObject>()
            val queued = journal.queue()
            val queuedAppointments = (0 until queued.length()).map { queued.getJSONObject(it) }.filter {
                it.optString("state") in listOf("pending", "blocked") && it.getJSONObject("payload").optLong("patient_id") == patientId
            }.map { it.getJSONObject("payload").optLong("appointment_id") }

            for (i in 0 until apps.length()) {
                val appointment = apps.getJSONObject(i)
                val status = appointment.optString("status")
                if (status != "scheduled" && status != "confirmed") continue
                if(appointment.optLong("id") in queuedAppointments) continue
                val patients = appointment.optJSONArray("patients") ?: JSONArray()
                for (j in 0 until patients.length()) {
                    if (patients.getJSONObject(j).optLong("id") == patientId && patients.getJSONObject(j).optString("completed_at").isBlank() && patients.getJSONObject(j).optString("visit_status").isBlank()) {
                        eligible.add(appointment)
                        break
                    }
                }
            }

            if (savedDraft != null && eligible.none { it.optLong("id") == savedDraft.optLong("appointment_id") }) {
                AlertDialog.Builder(this).setTitle("Збережена чернетка")
                    .setMessage("Чернетка стосується запису, який уже завершено або скасовано. Перевірте історію консультацій. Текст не буде автоматично перенесено на інший прийом.")
                    .setNegativeButton("Залишити", null)
                    .setPositiveButton("Видалити локальну чернетку") { _, _ ->
                        try { draftStore.remove(patientId); consultationDialog(patientId, patientName) }
                        catch (_: Exception) { showError("Не вдалося видалити чернетку") }
                    }.show()
                return@apiAsync
            }
            if (eligible.isEmpty() || (preferredAppointment > 0 && eligible.none { it.optLong("id") == preferredAppointment })) {
                showError(if(queuedAppointments.isNotEmpty()) "Консультація для доступного прийому вже у черзі. Відкрийте «Синхронізація» для перегляду." else "На обрану дату немає завантаженого активного запису цього пацієнта.")
                return@apiAsync
            }

            val wrap = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(12), dp(6), dp(12), dp(18))
                setBackgroundColor(bg)
            }
            val scroll = ScrollView(this).apply { tag = "consultation-scroll"; addView(wrap) }

            val consultationHeader = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
            consultationHeader.addView(title(patientName, 20f), LinearLayout.LayoutParams(0, -2, 1f))
            val writingIndicator = unsentIcon()
            consultationHeader.addView(writingIndicator, LinearLayout.LayoutParams(dp(48), dp(48)))
            wrap.addView(consultationHeader)
            wrap.addView(caption("Зміни зберігаються автоматично."))

            val appointmentSpinner = Spinner(this)
            val appointmentLabels = eligible.map {
                it.optString("start").takeLast(5) + " · " + it.optString("room")
            }
            appointmentSpinner.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, appointmentLabels)
            appointmentSpinner.setSelection(0)
            if(preferredAppointment > 0 || savedDraft != null) {
                val selectedId = savedDraft?.optLong("appointment_id") ?: preferredAppointment
                val chosen = eligible.indexOfFirst { it.optLong("id") == selectedId }
                if(chosen >= 0) appointmentSpinner.setSelection(chosen)
            }

            val typeValues = listOf("primary", "repeat", "crisis", "individual", "family", "child", "group")
            val typeLabels = listOf("Первинна", "Повторна", "Кризова", "Індивідуальна", "Сімейна", "Дитяча", "Групова")
            val typeSpinner = Spinner(this)
            typeSpinner.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, typeLabels)

            val riskValues = listOf("low", "moderate", "high", "critical")
            val riskLabels = listOf("Низький", "Помірний", "Високий", "Критичний")
            val riskSpinner = Spinner(this)
            riskSpinner.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, riskLabels)

            fun plannedMinutes(): Int {
                val a = eligible[appointmentSpinner.selectedItemPosition]
                return runCatching { java.time.Duration.between(java.time.LocalDateTime.parse(a.getString("start")), java.time.LocalDateTime.parse(a.getString("end"))).toMinutes().toInt().coerceIn(10,480) }.getOrDefault(60)
            }
            val requestText = edit("Запит / причина звернення").apply { minLines = 2 }
            val stateText = edit("Скарги та стан пацієнта").apply { minLines = 2 }
            val workDone = edit("Опишіть проведену роботу").apply { minLines = 3 }
            val note = edit("Приватна нотатка психолога").apply { minLines = 3 }
            val goals = edit("Цілі роботи").apply { minLines = 2 }
            val next = edit("План наступної консультації").apply { minLines = 2 }
            val homework = edit("Домашнє завдання").apply { minLines = 2 }
            val recommendations = edit("Рекомендації").apply { minLines = 2 }
            val resultText = edit("Результат / динаміка").apply { minLines = 2 }

            val flagValues = listOf(
                "anxiety" to "Тривога",
                "depression" to "Депресивні прояви",
                "ptsd" to "ПТСР / флешбеки",
                "sleep" to "Порушення сну",
                "panic" to "Панічні прояви",
                "aggression" to "Агресія / дратівливість",
                "family_conflict" to "Сімейний конфлікт",
                "burnout" to "Емоційне виснаження",
                "suicide" to "Суїцидальний ризик",
                "harm_others" to "Ризик для оточення",
                "urgent_followup" to "Терміновий повторний контакт",
                "doctor_referral" to "Скерування до лікаря / психіатра",
                "family_work" to "Потреба у сімейній роботі",
                "group_work" to "Потреба у груповій роботі"
            )
            val flagChecks = flagValues.map { pair ->
                CheckBox(this).apply {
                    text = pair.second
                    minHeight = dp(48)
                    setTextColor(ink)
                    textSize = 13f
                }
            }

            fun focusField(field: EditText) {
                field.requestFocus(); scroll.post { scroll.smoothScrollTo(0, field.top + (field.parent as View).top) }
            }
            fun addGap(parent: LinearLayout, value: Int = 8) = parent.addView(spacer(value))
            fun section(name: String, hint: String, build: (LinearLayout) -> Unit) {
                val box = card()
                box.background = rounded(MobileUi.panel, 18, line)
                val header = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
                header.addView(TextView(this).apply { text = "▪"; textSize = 30f; setTextColor(forest) }, LinearLayout.LayoutParams(dp(30),dp(40)))
                header.addView(title(name, 19f)); box.addView(header); box.addView(caption(hint))
                build(box)
                wrap.addView(box)
            }

            section("Дані прийому", "Прийом визначено автоматично за вибраним пацієнтом.") { box ->
                box.addView(caption("Час прийому: " + eligible[appointmentSpinner.selectedItemPosition].optString("start").takeLast(5)))
                addGap(box)
                box.addView(caption("Тип консультації"))
                box.addView(typeSpinner)

            }

            section("Скарги та спостереження", "Запит пацієнта й поточний стан.") { box ->
                box.addView(caption("Основний запит — коротко, бажано словами пацієнта"))
                box.addView(requestText)
                addGap(box)
                box.addView(caption("Стан на початку — спостереження, скарги, важливі зміни"))
                box.addView(stateText)
            }

            section("Проведена робота", "Нотатка, проведена робота, цілі та результат.") { box ->
                box.addView(caption("Проведена робота / техніки / інтервенції"))
                box.addView(workDone)
                addGap(box)
                box.addView(caption("Приватна нотатка психолога"))
                box.addView(note)
                box.addView(secondary("Розгорнути нотатку для зручного введення") {
                    val large = edit("Приватна нотатка").apply {
                        setText(note.text)
                        minLines = 10
                        maxLines = 18
                        textSize = 18f
                        setSelection(text.length)
                    }
                    val holder = LinearLayout(this).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(dp(16), dp(10), dp(16), dp(10))
                        addView(large)
                    }
                    AlertDialog.Builder(this)
                        .setTitle("Зручний редактор нотатки")
                        .setView(holder)
                        .setNegativeButton("Скасувати", null)
                        .setPositiveButton("Перенести в запис") { _, _ ->
                            note.setText(large.text.toString())
                            note.setSelection(note.text.length)
                        }.show()
                })
                addGap(box)
                box.addView(caption("Цілі поточного етапу"))
                box.addView(goals)
                addGap(box)
                box.addView(caption("Результат / динаміка наприкінці зустрічі"))
                box.addView(resultText)
            }

            var referral = savedDraft?.optJSONObject("referral")
            var referralChanged: () -> Unit = {}
            val referralLabel = caption("")
            val removeReferral = secondary("Прибрати направлення") {}
            val referralButton = secondary("Додати направлення") {
                editConsultationReferral(referral) { selection ->
                    referral = selection
                    referralChanged()
                }
            }
            fun showReferral() {
                referralLabel.text = referral?.optString("destination_type").orEmpty()
                val visible = if(referral == null) View.GONE else View.VISIBLE
                referralLabel.visibility = visible
                removeReferral.visibility = visible
                referralButton.text = if(referral == null) "Додати направлення" else "Редагувати направлення"
            }
            removeReferral.setOnClickListener { referral = null; referralChanged() }
            showReferral()
            section("Рекомендації та подальший план", "Домашнє завдання й план наступної зустрічі.") { box ->
                box.addView(caption("План наступної консультації"))
                box.addView(next)
                addGap(box)
                box.addView(caption("Домашнє завдання"))
                box.addView(homework)
                addGap(box)
                box.addView(caption("Рекомендації"))
                box.addView(recommendations)
                addGap(box)
                box.addView(referralLabel)
                box.addView(referralButton)
                box.addView(removeReferral)
            }

            section("Ризики та контроль", "Позначте лише оцінені вами ризики.") { box ->
                box.addView(caption("Рівень ризику"))
                box.addView(riskSpinner)
                addGap(box)
                box.addView(title("Важливі позначки", 15f))
                flagChecks.forEach { box.addView(it) }
            }

            val draftStatus = caption("Зміни зберігаються автоматично")
            wrap.addView(draftStatus)
            val textFields = linkedMapOf("note" to note, "goals" to goals, "next_plan" to next,
                "homework" to homework, "recommendations" to recommendations, "request_text" to requestText,
                "state_text" to stateText, "work_done" to workDone, "result_text" to resultText)
            if (savedDraft != null) {
                textFields.forEach { (key, field) -> field.setText(savedDraft.optString(key)) }
                typeSpinner.setSelection(typeValues.indexOf(savedDraft.optString("consultation_type", "repeat")).coerceAtLeast(0))
                riskSpinner.setSelection(riskValues.indexOf(savedDraft.optString("risk_level", "low")).coerceAtLeast(0))
                val selected = eligible.indexOfFirst { it.optLong("id") == savedDraft.optLong("appointment_id") }
                if (selected >= 0) appointmentSpinner.setSelection(selected)
                val flags = savedDraft.optJSONArray("risk_flags") ?: JSONArray()
                flagChecks.forEachIndexed { index, check -> check.isChecked = (0 until flags.length()).any { flags.optString(it) == flagValues[index].first } }
            }
            fun snapshot(): JSONObject {
                val flags = JSONArray(); flagChecks.forEachIndexed { index, check -> if (check.isChecked) flags.put(flagValues[index].first) }
                val value = JSONObject().put("client_key", clientKey).put("consult_date", draftDate)
                    .put("appointment_id", eligible[appointmentSpinner.selectedItemPosition].getLong("id"))
                    .put("duration_minutes", plannedMinutes())
                    .put("consultation_type", typeValues[typeSpinner.selectedItemPosition])
                    .put("risk_level", riskValues[riskSpinner.selectedItemPosition]).put("risk_flags", flags)
                    .put("referral", referral ?: JSONObject.NULL)
                textFields.forEach { (key, field) -> value.put(key, field.text.toString()) }; return value
            }
            val tools = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16),dp(16),dp(16),dp(16)) }
            writingIndicator.setOnClickListener {
                if(draftStore.read(patientId)?.optBoolean("sync_blocked") == true) {
                    (tools.parent as? android.view.ViewGroup)?.removeView(tools)
                    AlertDialog.Builder(this).setTitle("Перевірка передавання").setView(tools).setPositiveButton("Закрити", null).show()
                } else syncNow()
            }
            var submitted = false
            var serverRevision = savedDraft?.optInt("server_version", 0) ?: 0
            fun persistDraft() {
                if (submitted) return
                try {
                    val local = draftStore.saveEditing(patientId, snapshot().put("server_version", serverRevision).put("scroll_y",scroll.scrollY))
                    serverRevision = local.optInt("server_version")
                    writingIndicator.visibility = if(DraftSync.transferred(local)) View.GONE else View.VISIBLE
                    draftStatus.text = if(DraftSync.transferred(local)) "Запис передано на сервер" else "Запис збережено на телефоні"
                    scheduleDraftSync()
                }
                catch (_: Exception) { draftStatus.text = "Не вдалося зберегти текст. Залиште цю форму відкритою." }
            }
            draftIndicatorRefresh = {
                val local = draftStore.read(patientId)
                if(local != null) {
                    serverRevision = local.optInt("server_version")
                    writingIndicator.visibility = if(DraftSync.transferred(local)) View.GONE else View.VISIBLE
                    draftStatus.text = if(DraftSync.transferred(local)) "Запис передано на сервер" else if(local.optBoolean("sync_blocked")) "Потрібна перевірка серверної версії" else "Запис збережено на телефоні"
                }
            }
            // Encrypted drafts were written on every keystroke and every scroll pixel.
            // Debounce while typing, but always flush on close so nothing is lost.
            val localSaveHandler = android.os.Handler(android.os.Looper.getMainLooper())
            val localSaveTask = Runnable { persistDraft() }
            fun queueLocalSave() {
                localSaveHandler.removeCallbacks(localSaveTask)
                localSaveHandler.postDelayed(localSaveTask, 420)
            }
            referralChanged = { showReferral(); queueLocalSave() }
            val watcher = object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) { queueLocalSave() }
                override fun afterTextChanged(s: Editable?) {}
            }
            textFields.values.forEach { it.addTextChangedListener(watcher) }
            flagChecks.forEach { it.setOnCheckedChangeListener { _, _ -> queueLocalSave() } }
            val selectionWatcher = object : android.widget.AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent: android.widget.AdapterView<*>?, view: View?, position: Int, id: Long) { queueLocalSave() }
                override fun onNothingSelected(parent: android.widget.AdapterView<*>?) {}
            }
            listOf(appointmentSpinner, typeSpinner, riskSpinner).forEach { it.onItemSelectedListener = selectionWatcher }

            val dialog = AlertDialog.Builder(this)
                .setTitle("Консультація")
                .setView(scroll)
                .setNegativeButton("Закрити", null)
                .setPositiveButton("Завершити", null)
                .create()
            consultationWindow = dialog
            scroll.setOnScrollChangeListener { _, _, _, _, _ -> queueLocalSave() }
            scroll.post {scroll.scrollTo(0,savedDraft?.optInt("scroll_y",0) ?: 0)}
            dialog.setOnDismissListener {
                localSaveHandler.removeCallbacks(localSaveTask)
                persistDraft()
                draftIndicatorRefresh = null
                if (consultationWindow === dialog) consultationWindow = null
            }
            tools.addView(secondary("Повторити передавання") {
                persistDraft(); syncNow()
            })
            tools.addView(secondary("Відновити серверний запис") {
                apiAsync("GET", "/api/patients/$patientId/draft") { value ->
                    val remote = value as JSONObject
                    val payload = remote.optJSONObject("payload")
                    if (payload == null) showError("Серверного запису поки немає")
                    else AlertDialog.Builder(this).setTitle("Відновити чернетку?")
                        .setMessage("Текст у цьому вікні буде замінено серверною версією. Незбережені локальні зміни буде втрачено.")
                        .setNegativeButton("Залишити локальну", null)
                        .setPositiveButton("Відновити") { _, _ ->
                            try {
                                draftStore.save(patientId, payload.put("server_version", remote.optInt("version")))
                                submitted = true; dialog.dismiss(); consultationDialog(patientId, patientName)
                            } catch (_: Exception) { showError("Не вдалося зберегти зашифровану чернетку") }
                        }.show()
                }
            })

            dialog.setOnShowListener {
                dialog.getButton(AlertDialog.BUTTON_POSITIVE).apply {
                    isAllCaps = false; textSize = 15f; setTextColor(MobileUi.onAccent)
                    background = rounded(forest, 28); setPadding(dp(18), dp(10), dp(18), dp(10)); minHeight = dp(48)
                }
                dialog.getButton(AlertDialog.BUTTON_NEGATIVE).apply { isAllCaps = false; setTextColor(muted) }
                dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                    if(workDone.text.isBlank() && note.text.isBlank()) {
                        focusField(workDone)
                        Toast.makeText(this, "Опишіть проведену роботу або додайте нотатку.", Toast.LENGTH_LONG).show()
                        return@setOnClickListener
                    }

                    val payload = snapshot().put("patient_id", patientId)
                    dialog.getButton(AlertDialog.BUTTON_POSITIVE).isEnabled = false
                    textFields.values.forEach { it.isEnabled = false }
                    listOf(appointmentSpinner, typeSpinner, riskSpinner).forEach { it.isEnabled = false }
                    flagChecks.forEach { it.isEnabled = false }
                    referralButton.isEnabled = false; removeReferral.isEnabled = false
                    persistDraft(); submitted = true
                    val base = server; val auth = token; val uid = userId
                    io.execute {
                        var error: String? = null
                        try {
                            synchronized(DraftSync.lock) {
                                check(token == auth && server == base) { "Сесію завершено. Запис залишається на телефоні." }
                                val latest = draftStore.read(patientId)
                                check(latest?.optBoolean("sync_blocked") != true) { "Натисніть значок передавання та перевірте серверну версію. Локальний текст збережено." }
                                if((latest?.optInt("server_version", 0) ?: 0) > 0) payload.put("draft_version", latest!!.optInt("server_version"))
                                journal.enqueue(payload, patientName)
                                draftStore.remove(patientId)
                                OfflineSyncJob.schedule(this, base, uid)
                            }
                        } catch(e: Exception) { error = e.message ?: "Не вдалося зафіксувати запис" }
                        runOnUiThread {
                            if(isDestroyed || token != auth || server != base) return@runOnUiThread
                            if(error == null) {
                                dialog.dismiss()
                                Toast.makeText(this, "Запис збережено. Значок зникне після підтвердження сервера.", Toast.LENGTH_LONG).show()
                                AppointmentReminders.refreshFromCache(this, server, userId)
                                updateConnectionStatus(); syncNow(); renderHomeScreen("completed")
                            } else {
                                submitted = false
                                dialog.getButton(AlertDialog.BUTTON_POSITIVE).isEnabled = true
                                textFields.values.forEach { it.isEnabled = true }
                                listOf(appointmentSpinner, typeSpinner, riskSpinner).forEach { it.isEnabled = true }
                                flagChecks.forEach { it.isEnabled = true }
                                referralButton.isEnabled = true; removeReferral.isEnabled = true
                                showError(error!!)
                            }
                        }
                    }
                }
            }
            dialog.show()
            dialog.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(bg))
            dialog.window?.setLayout(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.MATCH_PARENT)
            dialog.window?.let { lightSystemBars(it) }
            dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
    }

    private fun editConsultationReferral(existing: JSONObject?, save: (JSONObject) -> Unit) {
        val form = root()
        val destinations = referralDestinations.toMutableList()
        val selected = existing?.optString("destination_type").orEmpty()
        if(selected.isNotBlank() && selected !in destinations) destinations.add(selected)
        val destination = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, destinations)
            setSelection(destinations.indexOf(selected).coerceAtLeast(0))
        }
        val name = edit("Заклад або спеціаліст (необов’язково)").apply {
            filters = arrayOf(Utf8LengthFilter(200))
            setText(existing?.optString("destination_name").orEmpty())
        }
        val reason = edit("Причина направлення (необов’язково)").apply {
            filters = arrayOf(Utf8LengthFilter(3000))
            minLines = 2
            setText(existing?.optString("reason").orEmpty())
        }
        form.addView(caption("До кого направити"))
        form.addView(destination)
        form.addView(name)
        form.addView(reason)
        AlertDialog.Builder(this)
            .setTitle("Направлення")
            .setView(scroll(form))
            .setNegativeButton("Скасувати", null)
            .setPositiveButton("Додати до консультації") { _, _ ->
                save(JSONObject().put("destination_type", destination.selectedItem.toString())
                    .put("destination_name", name.text.toString().trim())
                    .put("reason", reason.text.toString().trim()))
            }
            .show()
    }

    private fun logout() {
        LiveShiftService.stop(this)
        ShiftNotifications.clear(this)
        StaffMessageNotifications.clear(this)
        consultationWindow?.dismiss(); consultationWindow = null
        AppointmentReminders.cancel(this)
        val oldToken = token
        val oldServer = server
        if(userId > 0) runCatching { offlineStore().revokeSession() }
        token = ""
        role = ""
        offlineMode = false
        workspaceReady = false
        userId = 0
        pendingPdf = null
        pdfPreview?.close(); pdfPreview = null
        java.io.File(cacheDir, "documents").deleteRecursively()
        io.execute { try { requestAt(oldServer, "POST", "/api/logout", JSONObject(), oldToken) } catch (_: Exception) { } }
        loginScreen()
    }

    private fun requestNotificationAccess() {
        if(Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 4200)
        else startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if(requestCode == 4200 && userId > 0) { ShiftNotifications.refresh(this, server, userId); refreshAppointments() }
    }

    private fun settingsScreen() {
        selectedNavigation = "more"; backAction = { homeScreen() }
        val body = root(); body.addView(topBar("Налаштування", ::homeScreen))
        listOf("Оповіщення", "Оформлення", "Редагування", "Підключення").forEach { section ->
            body.addView(secondary(section) { settingsDetailsScreen(section) })
        }
        body.addView(caption("Lemvori Care ${BuildConfig.VERSION_NAME}")); mount(scroll(body))
    }
    private fun settingsDetailsScreen(section: String) {
        selectedNavigation = "more"; backAction = { settingsScreen() }
        val body = root(); body.addView(topBar(section, ::settingsScreen))
        when(section) {
            "Оповіщення" -> {
        body.addView(title("Оповіщення", 20f))
        val tone=prefs.getString("consultation_ringtone",null)
        val toneName=if(tone==null) "Мелодія Lemvori Care" else if(tone.isBlank()) "Без звуку" else runCatching { android.media.RingtoneManager.getRingtone(this,android.net.Uri.parse(tone))?.getTitle(this) }.getOrNull() ?: "Обрана мелодія"
        body.addView(caption("Поточна мелодія: $toneName"))
        body.addView(secondary("Вибрати мелодію консультації") {
            val picker = Intent(android.media.RingtoneManager.ACTION_RINGTONE_PICKER)
                .putExtra(android.media.RingtoneManager.EXTRA_RINGTONE_TYPE, android.media.RingtoneManager.TYPE_NOTIFICATION or android.media.RingtoneManager.TYPE_ALARM)
                .putExtra(android.media.RingtoneManager.EXTRA_RINGTONE_TITLE,"Мелодія Lemvori Care")
                .putExtra(android.media.RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT,true)
            prefs.getString("consultation_ringtone",null)?.let { picker.putExtra(android.media.RingtoneManager.EXTRA_RINGTONE_EXISTING_URI,android.net.Uri.parse(it)) }
            runCatching { startActivityForResult(picker,4201) }.onFailure { showError("Вибір мелодії недоступний. Відкрийте налаштування оповіщень Android.") }
        })
        body.addView(secondary("Мелодія Lemvori Care за замовчуванням") { prefs.edit().remove("consultation_ringtone").apply();AppointmentReminders.channel(this);Toast.makeText(this,"Мелодію Lemvori Care відновлено",Toast.LENGTH_SHORT).show() })
        body.addView(CheckBox(this).apply {
            text = "Звукове нагадування на час консультації"; setTextColor(ink)
            isChecked = prefs.getBoolean("reminders_enabled", true)
            setOnCheckedChangeListener { _, enabled ->
                prefs.edit().putBoolean("reminders_enabled", enabled).apply()
                if(enabled) refreshAppointments() else AppointmentReminders.cancel(this@MainActivity)
            }
        })
        body.addView(caption(if(AppointmentReminders.allowed(this)) "Оповіщення увімкнено" else "Android блокує оповіщення. Дозвольте їх у налаштуваннях телефона."))
        body.addView(primary("Перевірити дзвінок консультації") {
            if(AppointmentReminders.allowed(this)) AppointmentReminders.test(this)
            else requestNotificationAccess()
        })
        body.addView(secondary("Зупинити тестовий дзвінок") { AppointmentReminders.stopTest(this) })
        body.addView(secondary("Перевірити повідомлення у шторці") {
            if(AppointmentReminders.allowed(this)) ShiftNotifications.testMessage(this)
            else requestNotificationAccess()
        })
        listOf("shift_notification" to "Показувати активну зміну у шторці", "new_visit_notifications" to "Повідомляти про нові консультації", "workflow_notifications" to "Прибуття та зміни прийомів", "live_shift" to "Фоновий зв’язок під час зміни").forEach { (key, label) ->
            body.addView(CheckBox(this).apply {
                text = label; setTextColor(ink); isChecked = prefs.getBoolean(key, true)
                setOnCheckedChangeListener { _, enabled ->
                    prefs.edit().putBoolean(key, enabled).apply()
                    if(key=="live_shift") { if(enabled)refreshAppointments() else LiveShiftService.stop(this@MainActivity) }
                    if(userId > 0) ShiftNotifications.refresh(this@MainActivity, server, userId)
                }
            })
        }
        body.addView(caption("Зміна залишається у шторці після закриття застосунку, поки діє сесія. Нові записи перевіряються у фоні; Android може затримати оновлення. Примусова зупинка вимикає фонову роботу до наступного запуску."))
        body.addView(secondary("Звук і дозволи оповіщень") {
            AppointmentReminders.channel(this)
            startActivity(Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, AppointmentReminders.CHANNEL))
        })
        if(Build.VERSION.SDK_INT >= 31) {
            body.addView(caption(if(AppointmentReminders.exact(this)) "Точний час нагадування дозволено" else "Без дозволу на точні будильники Android може затримати нагадування."))
            body.addView(secondary("Дозволити точний час нагадування") {
                startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, android.net.Uri.parse("package:$packageName")))
            })
        }
            }
            "Оформлення" -> {
        body.addView(title("Оформлення", 20f))
        body.addView(caption("Розмір тексту"))
        val sizes = listOf("Стандартний", "Збільшений", "Великий")
        body.addView(Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, sizes)
            setSelection(prefs.getInt("text_size", 0)); minimumHeight = dp(48)
            onItemSelectedListener = object : android.widget.AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent: android.widget.AdapterView<*>?, view: View?, position: Int, id: Long) {
                    prefs.edit().putInt("text_size", position).apply()
                }
                override fun onNothingSelected(parent: android.widget.AdapterView<*>?) {}
            }
        })
        body.addView(caption("Новий розмір застосовується при наступному відкритті екрана."))
            }
            "Редагування" -> {
        body.addView(title("Редагування", 20f))
        body.addView(CheckBox(this).apply {
            text = "Виділяти весь текст при натисканні поля"; setTextColor(ink)
            isChecked = prefs.getBoolean("select_all", false)
            setOnCheckedChangeListener { _, value -> prefs.edit().putBoolean("select_all", value).apply() }
        })
        val screenAwake = CheckBox(this).apply {
            text = "Не вимикати екран під час роботи"
            isChecked = prefs.getBoolean("keep_screen_on", false)
            setOnCheckedChangeListener { _, checked ->
                prefs.edit().putBoolean("keep_screen_on", checked).apply()
                if (checked) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
        body.addView(screenAwake)
            }
            "Підключення" -> {
        body.addView(caption(server))
        body.addView(caption("Програма ${BuildConfig.VERSION_NAME}"))
        body.addView(secondary("Перевірити з’єднання") {
            apiAsync("GET", "/api/health") { value ->
                val health = value as JSONObject
                showError("Сервер доступний: Lemvori Care " + health.optString("version") + " · " + health.optString("platform"))
            }
        })
        body.addView(caption("Адміністратор публікує оновлення на сервері центру. Коли нова версія доступна, Lemvori Care сповістить вас."))
        body.addView(secondary("Вийти й змінити сервер") {
            AlertDialog.Builder(this).setTitle("Змінити сервер?")
                .setMessage("Поточну сесію буде завершено. Перевірте нову HTTPS-адресу та сертифікат.")
                .setPositiveButton("Продовжити") { _, _ -> logout(); setupScreen() }
                .setNegativeButton("Скасувати", null).show()
        })
            }
        }
        mount(scroll(body))
    }
    private fun passwordScreen() {
        selectedNavigation = "more"; backAction = { homeScreen() }
        val body = root(); body.addView(topBar("Змінити пароль", ::homeScreen))
        val old = edit("Поточний пароль", true)
        val next = edit("Новий пароль — від одного символу", true)
        val repeat = edit("Повторіть новий пароль", true)
        body.addView(old); body.addView(spacer()); body.addView(next); body.addView(spacer()); body.addView(repeat)
        body.addView(primary("Зберегти новий пароль") {
            if (next.text.toString() != repeat.text.toString()) { showError("Паролі не збігаються"); return@primary }
            apiAsync("POST", "/api/account/password", JSONObject().put("current_password", old.text.toString()).put("new_password", next.text.toString())) {
                logout()
                Toast.makeText(this, "Пароль змінено. Увійдіть знову на всіх пристроях.", Toast.LENGTH_LONG).show()
            }
        })
        mount(scroll(body))
    }

    private fun supervisionsScreen() {
        backAction = { renderHomeScreen() }; val body = root(); body.addView(topBar("Мої супервізії", { renderHomeScreen() })); mount(scroll(body))
        apiAsync("GET", "/api/supervisions") { value ->
            val rows = value as JSONArray
            if(rows.length() == 0) body.addView(caption("Призначених супервізій поки немає."))
            for(i in 0 until rows.length()) {
                val item = rows.getJSONObject(i); val box = card()
                box.addView(title(item.optString("topic", "Супервізія"), 18f))
                box.addView(caption(item.optString("scheduled_at") + " · " + item.optString("supervisor")))
                box.addView(caption("Опис випадку: " + item.optString("case_summary")))
                box.addView(caption("Рекомендації супервізора: " + item.optString("recommendations")))
                box.addView(secondary("Описати випадок") {
                    val field = edit("Без персональних даних").apply { minLines = 5; setText(item.optString("case_summary")) }
                    val dialog = AlertDialog.Builder(this).setTitle("Мій опис випадку").setView(field).setNegativeButton("Скасувати", null).setPositiveButton("Зберегти", null).create()
                    dialog.setOnShowListener { dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                        val save = dialog.getButton(AlertDialog.BUTTON_POSITIVE); save.isEnabled = false
                        apiAsync("PATCH", "/api/supervisions/" + item.getLong("id"), JSONObject().put("case_summary", field.text.toString()),
                            onError = { save.isEnabled = true; showError(it) }) { dialog.dismiss(); supervisionsScreen() }
                    } }; dialog.show()
                }); body.addView(box); body.addView(spacer())
            }
        }
    }

    private fun reportScreen() {
        backAction = { homeScreen() }
        val day = currentShiftDate()
        val body = root()
        body.addView(topBar("Звіт за зміну", ::homeScreen))
        body.addView(caption(day + " · консультації та звіт доступні адміністрації центру після передавання"))

        val summary = edit("Підсумок роботи за зміну").apply { minLines = 4 }
        val incidents = edit("Важливі події / ризики").apply { minLines = 3 }
        val handover = edit("Передача / що проконтролювати").apply { minLines = 3 }
        val critical = CheckBox(this).apply {
            text = "Були критичні випадки"
            setTextColor(ink)
        }
        val notifyAdmin = CheckBox(this).apply {
            text = "Потрібен контроль адміністратора"
            setTextColor(ink)
        }
        val notifyDirector = CheckBox(this).apply {
            text = "Повідомити керівника"
            setTextColor(ink)
        }

        body.addView(summary)
        body.addView(spacer(7))
        body.addView(incidents)
        body.addView(spacer(7))
        body.addView(handover)
        body.addView(spacer(7))
        body.addView(critical)
        body.addView(notifyAdmin)
        body.addView(notifyDirector)

        val statusCard = card()
        statusCard.background = rounded(forestSoft, 15, line)
        val statusText = caption("Перевіряємо, чи є вже збережений звіт…")
        statusCard.addView(statusText)
        body.addView(statusCard)
        body.addView(spacer(10))

        val reportStore = offlineStore()
        val savedReport = reportStore.reportDraft(day)
        fun payload() = JSONObject().put("shift_date", day)
            .put("summary", summary.text.toString()).put("incidents", incidents.text.toString())
            .put("handover", handover.text.toString()).put("critical_cases", critical.isChecked)
            .put("notify_admin", notifyAdmin.isChecked).put("notify_director", notifyDirector.isChecked)
        fun fill(current: JSONObject) {
            summary.setText(current.optString("summary")); incidents.setText(current.optString("incidents"))
            handover.setText(current.optString("handover")); critical.isChecked = current.optBoolean("critical_cases")
            notifyAdmin.isChecked = current.optBoolean("notify_admin"); notifyDirector.isChecked = current.optBoolean("notify_director")
        }
        if(savedReport != null) fill(savedReport)
        val watcher = object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                runCatching { reportStore.saveReportDraft(day, payload()) }.onFailure { statusText.text = "Не вдалося зберегти чернетку звіту" }
            }
            override fun afterTextChanged(s: Editable?) {}
        }
        listOf(summary, incidents, handover).forEach { it.addTextChangedListener(watcher) }
        listOf(critical, notifyAdmin, notifyDirector).forEach { check -> check.setOnCheckedChangeListener { _, _ ->
            runCatching { reportStore.saveReportDraft(day, payload()) }
        } }
        body.addView(caption("Текст звіту зберігається як зашифрована чернетка. Завершіть або перевірте всі консультації перед виходом."))
        var submitting = false
        var saveButton: Button? = null
        var finishButton: Button? = null
        fun submit(finish: Boolean) {
            if(submitting) return
            if(summary.text.toString().isBlank()) { showError("Заповніть підсумок роботи."); return }
            val drafts = DraftStore(this, server, userId)
            if(finish && drafts.patients().isNotEmpty()) {
                showError("Є незавершені чернетки консультацій. Перевірте їх у меню «Мої чернетки» перед завершенням зміни."); return
            }
            val report = payload()
            try { reportStore.saveReportDraft(day, report) } catch(_: Exception) { showError("Не вдалося зберегти чернетку звіту"); return }
            submitting = true; saveButton?.isEnabled = false; finishButton?.isEnabled = false
            listOf(summary, incidents, handover).forEach { it.isEnabled = false }
            listOf(critical, notifyAdmin, notifyDirector).forEach { it.isEnabled = false }
            val auth = token; val base = server; val epoch = sceneEpoch
            statusText.text = "Передаємо консультації та звіт…"
            io.execute {
                var error: String? = null; var count = 0
                try {
                    val authorized = ConsultationSync(reportStore) { record ->
                        check(reportStore.session()?.optString("token") == auth) { "Сесію завершено. Увійдіть знову." }
                        try { requestAt(base, "POST", ConsultationSync.path(record), record, auth) as JSONObject }
                        catch(e: ApiError) { throw SyncFailure(e.status, e.message ?: "Помилка сервера") }
                    }.run()
                    check(authorized) { "Сесія завершилась. Увійдіть знову; записи залишаються на телефоні." }
                    val rows = reportStore.queue()
                    check(!(0 until rows.length()).any { rows.getJSONObject(it).optString("state") in listOf("pending", "blocked") }) {
                        "Є записи, які сервер ще не підтвердив. Перевірте синхронізацію. Чернетка звіту збережена."
                    }
                    check(reportStore.session()?.optString("token") == auth) { "Сесію завершено. Увійдіть знову." }
                    count = (requestAt(base, "POST", "/api/shift-reports", report, auth) as JSONObject).optInt("consultations_count")
                    reportStore.clearReportDraft(day, report)
                } catch(e: Exception) { error = e.message ?: "Немає з’єднання. Чернетка звіту збережена." }
                runOnUiThread {
                    if(token != auth || server != base || sceneEpoch != epoch || isDestroyed) return@runOnUiThread
                    submitting = false; saveButton?.isEnabled = true; finishButton?.isEnabled = true
                    listOf(summary, incidents, handover).forEach { it.isEnabled = true }
                    listOf(critical, notifyAdmin, notifyDirector).forEach { it.isEnabled = true }
                    if(error != null) { statusText.text = error; showError(error!!) }
                    else {
                        statusText.text = "Передано на сервер · консультацій: $count"
                        Toast.makeText(this, if(finish) "Зміну завершено. Консультації та звіт доступні на ПК." else "Звіт передано на сервер", Toast.LENGTH_LONG).show()
                        if(finish) logout()
                    }
                }
            }
        }
        saveButton = primary("Зберегти / оновити звіт") { submit(false) }; body.addView(saveButton)
        finishButton = primary("Завершити зміну й передати записи") {
            AlertDialog.Builder(this).setTitle("Завершити мою зміну?")
                .setMessage("Додаток передасть завершені консультації та звіт на сервер і вийде з облікового запису після підтвердження. Загальну зміну центру закриває адміністратор.")
                .setNegativeButton("Продовжити роботу", null).setPositiveButton("Завершити") { _, _ -> submit(true) }.show()
        }; body.addView(finishButton)
        mount(scroll(body))

        apiAsync("GET", "/api/shift-reports?from=$day&to=$day", onError = { statusText.text = "Сервер недоступний. Чернетка звіту залишається на телефоні." }) { result ->
            val rows = result as JSONArray
            if (rows.length() > 0 && savedReport == null && !submitting && summary.text.isBlank() && incidents.text.isBlank() && handover.text.isBlank()) {
                val current = rows.getJSONObject(0)
                summary.setText(current.optString("summary"))
                incidents.setText(current.optString("incidents"))
                handover.setText(current.optString("handover"))
                critical.isChecked = current.optBoolean("critical_cases")
                notifyAdmin.isChecked = current.optBoolean("notify_admin")
                notifyDirector.isChecked = current.optBoolean("notify_director")
                statusText.text = "Звіт уже збережений · консультацій: " + current.optInt("consultations_count") + " · можна редагувати"
            } else {
                statusText.text = if(savedReport != null) "Відновлено чернетку звіту з телефона." else "Звіт за сьогодні ще не подано."
            }
        }
    }

    private fun roleLabel(value: String): String = when (value) {
        "admin" -> "Адміністратор"
        "reception" -> "Реєстратура"
        "psychologist" -> "Психолог"
        "director" -> "Керівник центру"
        else -> value
    }

    private fun statusLabel(value: String): String = when (value) {
        "draft" -> "Чернетка"
        "scheduled" -> "Заплановано"
        "confirmed" -> "Підтверджено"
        "completed" -> "Проведено"
        "cancelled" -> "Скасовано"
        "no_show" -> "Не з’явився"
        else -> value
    }

    private fun handleBackNavigation() {
        val menu = sideMenu
        if(menu?.isShowing == true) menu.dismiss()
        else if(backAction != null) backAction?.invoke()
        else if(token.isNotBlank()) moveTaskToBack(true)
        else finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() { handleBackNavigation() }

}

