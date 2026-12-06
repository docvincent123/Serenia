const q = id => document.getElementById(id);
const statuses = {
 unpaired: 'Без підписки', pending: 'Очікує плану', active: 'Активна',
 paused: 'Призупинена', expired: 'Строк завершився'
};
let csrf = '';
let centers = [];
let subscriptionCenter = '';

function notice(message, error = false) {
 const target = document.querySelector('dialog[open] .dialog-feedback') || q('notice');
 target.textContent = message;
 target.classList.toggle('error', error);
}

async function api(path, method = 'GET', body) {
 const headers = {};
 if (body) headers['Content-Type'] = 'application/json';
 if (csrf) headers['X-CSRF'] = csrf;
 const response = await fetch(path, {method, credentials:'same-origin', headers, body:body ? JSON.stringify(body) : undefined});
 const data = await response.json();
 if (!response.ok) throw new Error(data.error || 'Запит не виконано');
 return data;
}

function openDialog(id) {
 const dialog = q(id);
 const feedback = dialog.querySelector('.dialog-feedback');
 feedback.textContent = '';
 feedback.classList.remove('error');
 dialog.showModal();
}

function renderSession(user) {
 q('login-panel').hidden = Boolean(user);
 q('dashboard').hidden = !user;
 q('operator-label').hidden = !user;
 q('operator-label').textContent = user || '';
 q('logout').hidden = !user;
}

function badge(label, tone) {
 const node = document.createElement('span');
 node.className = 'chip' + (tone ? ' ' + tone : '');
 node.textContent = label;
 return node;
}
function cell(row, label) {
 const td = document.createElement('td');
 td.setAttribute('role', 'cell');
 if (label) td.dataset.label = label;
 row.append(td);
 return td;
}
function textLine(cell, tag, value) {
 if (!value) return;
 const line = document.createElement(tag);
 line.textContent = value;
 cell.append(line);
}
function button(label, click) {
 const result = document.createElement('button');
 result.className = 'secondary';
 result.type = 'button';
 result.textContent = label;
 result.onclick = click;
 return result;
}

function online(item) { return item.last_seen && Date.now() - Date.parse(item.last_seen) < 900000; }
function subscriptionStatus(item) {
 if (item.subscription_state === 'active' && item.subscription_expires_at * 1000 <= Date.now()) return 'expired';
 return item.subscription_state || 'unpaired';
}

function renderCenters() {
 const needle = q('center-search').value.trim().toLocaleLowerCase('uk');
 const filter = q('subscription-filter').value;
 const visible = centers.filter(item =>
  (filter === 'all' || subscriptionStatus(item) === filter) &&
  [item.name, item.city, item.server_id].some(term => String(term || '').toLocaleLowerCase('uk').includes(needle)));
 q('empty').hidden = visible.length > 0;
 q('empty').textContent = centers.length ? 'За цими умовами збігів немає.' : 'Підключіть перший сервер центру.';
 const rows = visible.map(item => {
  const row = document.createElement('tr');
  row.setAttribute('role', 'row');
  const identity = cell(row);
  textLine(identity, 'strong', item.name);
  textLine(identity, 'small', item.city);
  const subscription = cell(row, 'Підписка');
  const plan = document.createElement('div');
  subscription.append(plan);
  const state = subscriptionStatus(item);
  plan.append(badge(statuses[state], state === 'active' ? 'ok' : ['paused','expired','pending'].includes(state) ? 'warn' : ''));
  if (state !== 'unpaired') {
   textLine(plan, 'small', item.subscription_plan);
   if (item.subscription_expires_at) textLine(plan, 'small',
    'Діє до ' + new Date(item.subscription_expires_at * 1000).toLocaleDateString('uk-UA'));
   plan.append(button('Змінити підписку', () => editSubscription(item)));
  }
  const link = cell(row, 'Зв’язок');
  link.append(badge(online(item) ? 'На зв’язку' : 'Немає зв’язку', online(item) ? 'ok' : ''));
  const backup = cell(row, 'Резервування');
  const backupInfo = document.createElement('div');
  backup.append(backupInfo);
  backupInfo.append(badge(item.backup_status === 'ok' ? 'Копія передана' : item.backup_status === 'failed' ? 'Помилка копії' : 'Без підтвердження',
   item.backup_status === 'ok' ? 'ok' : item.backup_status === 'failed' ? 'warn' : ''));
  if (item.last_backup_at) textLine(backupInfo, 'small', new Date(item.last_backup_at).toLocaleString('uk-UA'));
  const control = cell(row, 'Сервер');
  const details = document.createElement('details');
  const summary = document.createElement('summary');
  summary.textContent = 'Технічні дані';
  details.append(summary);
  textLine(details, 'small', item.version ? 'Версія ' + item.version : 'Версія невідома');
  textLine(details, 'small', 'ID ' + item.server_id);
  const operations = document.createElement('div');
  operations.className = 'controls';
  operations.append(
   button(item.status === 'active' ? 'Призупинити' : 'Активувати', async () => {
    if (!confirm('Змінити стан технічного обліку центру?')) return;
    try {
     await api('/api/centers/' + item.id, 'PATCH', {status:item.status === 'active' ? 'paused' : 'active'});
     await reload();
     notice('Стан технічного обліку змінено.');
    } catch (e) { notice(e.message, true); }
   }),
   button('Новий ключ', async () => {
    if (!confirm('Замінити ключ технічного обліку центру «' + item.name + '»?')) return;
    try {
     const data = await api('/api/centers/' + item.id + '/rotate-token', 'POST', {});
     showToken(data.center_token);
     notice('Замініть ключ у /etc/solvia/operator-heartbeat-token.');
    } catch (e) { notice(e.message, true); }
   })
  );
  details.append(operations);
  control.append(details);
  return row;
 });
 q('centers').replaceChildren(...rows);
}

async function reload() {
 centers = (await api('/api/centers')).centers || [];
 q('center-count').textContent = centers.length;
 q('online-count').textContent = centers.filter(online).length;
 q('backup-count').textContent = centers.filter(item => item.backup_status !== 'ok').length;
 renderCenters();
}

function editSubscription(item) {
 const form = q('subscription-form');
 subscriptionCenter = item.id;
 q('subscription-center').textContent = item.name;
 form.elements.plan.value = item.subscription_plan || '';
 form.elements.day.value = item.subscription_expires_at ?
  new Date(item.subscription_expires_at * 1000 - 1).toISOString().slice(0, 10) : '';
 form.elements.seat_limit.value = item.seat_limit || '';
 form.elements.reports.checked = item.subscription_modules.includes('reports');
 form.elements.messages.checked = item.subscription_modules.includes('messages');
 form.elements.state.value = item.subscription_state === 'paused' ? 'paused' : 'active';
 openDialog('subscription-panel');
}

function showToken(token) {
 q('new-token').textContent = token;
 openDialog('token-panel');
}

q('login-form').onsubmit = async event => {
 event.preventDefault();
 try {
  const data = await api('/api/login', 'POST', {username:q('username').value,password:q('password').value});
  csrf = data.csrf;
  renderSession(q('username').value);
  q('password').value = '';
  await reload();
  notice('');
 } catch (e) { notice(e.message, true); }
};

q('pair-form').onsubmit = async event => {
 event.preventDefault();
 const form = event.currentTarget;
 const submit = event.submitter;
 submit.disabled = true;
 try {
  const ready = await api('/api/subscription/approve', 'POST', Object.fromEntries(new FormData(form)));
  form.reset();
  q('pair-panel').close();
  await reload();
  const item = centers.find(center => center.id === ready.id);
  if (item) editSubscription(item);
  notice('Сервер підключено. Тепер установіть умови підписки.');
 } catch (e) { notice(e.message, true); }
 finally { submit.disabled = false; }
};

q('subscription-form').onsubmit = async event => {
 event.preventDefault();
 const fields = new FormData(event.currentTarget);
 const submit = event.submitter;
 submit.disabled = true;
 try {
  await api('/api/centers/' + subscriptionCenter + '/subscription', 'PATCH', {
   plan:fields.get('plan'), state:fields.get('state'),
   expires_at:Math.floor(Date.parse(fields.get('day') + 'T00:00:00Z') / 1000) + 86400,
   seat_limit:Number(fields.get('seat_limit')),
   modules:['reports','messages'].filter(module => fields.has(module))
  });
  q('subscription-panel').close();
  await reload();
  notice('Підписку збережено. Сервер отримає план під час наступної перевірки.');
 } catch (e) { notice(e.message, true); }
 finally { submit.disabled = false; }
};

q('center-form').onsubmit = async event => {
 event.preventDefault();
 const form = event.currentTarget;
 try {
  const data = await api('/api/centers', 'POST', Object.fromEntries(new FormData(form)));
  form.reset();
  q('register-panel').close();
  showToken(data.center_token);
  await reload();
 } catch (e) { notice(e.message, true); }
};

q('pair-action').onclick = () => openDialog('pair-panel');
q('register-open').onclick = () => openDialog('register-panel');
for (const modal of ['pair','subscription','register','token']) q(modal + '-cancel').onclick = () => q(modal + '-panel').close();
q('token-panel').onclose = () => { q('new-token').textContent = ''; };
q('copy-token').onclick = async () => {
 try {
  await navigator.clipboard.writeText(q('new-token').textContent);
  notice('Ключ скопійовано.');
 } catch { notice('Виділіть і скопіюйте ключ вручну.', true); }
};
q('center-search').oninput = q('subscription-filter').onchange = renderCenters;
q('reload').onclick = () => reload().catch(e => notice(e.message, true));
q('logout').onclick = async () => {
 try { await api('/api/logout', 'POST', {}); }
 catch (e) { notice(e.message, true); return; }
 csrf = '';
 centers = [];
 q('centers').replaceChildren();
 renderSession('');
 notice('');
};

(async () => {
 try {
  const session = await api('/api/session');
  csrf = session.csrf || '';
  renderSession(session.authenticated ? session.operator : '');
  if (session.authenticated) await reload();
 } catch (e) { notice(e.message, true); }
})();
