"use strict";

const byId = id => document.getElementById(id);
const sections = ["setup", "home", "visit", "walk", "result"];
const storageKey = "lemvori-kiosk-terminal";
let terminal = localStorage.getItem(storageKey) || "";
let resetTimer;
let walkKey;
let busy = false;
let boardPending = false;

function show(id) {
  clearTimeout(resetTimer);
  for (const section of sections) byId(section).hidden = section !== id;
  byId("status").textContent = "";
  byId("code").value = "";
  byId(id).querySelector("h1").focus();
  if (id === "visit" || id === "walk" || id === "result") {
    resetTimer = setTimeout(returnHome, id === "result" ? 20000 : 90000);
  }
}

function returnHome() {
  if (busy) return;
  walkKey = undefined;
  byId("ticket").textContent = "";
  show(terminal ? "home" : "setup");
}

async function api(path, payload) {
  const headers = { Authorization: "Bearer " + terminal };
  if (payload) headers["Content-Type"] = "application/json";
  const response = await fetch("/api/kiosk/" + path, {
    method: payload ? "POST" : "GET",
    headers,
    body: payload ? JSON.stringify(payload) : undefined,
    cache: "no-store",
    signal: AbortSignal.timeout(10000),
  });
  const data = await response.json();
  if (!response.ok) {
    if (response.status === 401) {
      terminal = "";
      localStorage.removeItem(storageKey);
      byId("board").hidden = true;
      byId("called").replaceChildren();
      show("setup");
    }
    throw Error(data.error || "Не вдалося зв’язатися із сервером");
  }
  return data;
}

async function updateBoard(announceErrors = false) {
  if (!terminal || boardPending) return false;
  boardPending = true;
  try {
    const data = await api("board");
    const items = data.called.map(call => {
      const item = document.createElement("li");
      const number = document.createElement("strong");
      number.textContent = call.ticket;
      item.append(number, document.createTextNode(call.destination));
      return item;
    });
    byId("called").replaceChildren(...items);
    byId("board").hidden = items.length === 0;
    return true;
  } catch (error) {
    byId("board").hidden = true;
    if (announceErrors || !terminal) byId("status").textContent = error.message;
    return false;
  } finally {
    boardPending = false;
  }
}

async function requestTicket(path, payload, button) {
  if (busy) return;
  clearTimeout(resetTimer);
  busy = true;
  button.disabled = true;
  byId("status").textContent = "";
  try {
    const data = await api(path, payload);
    byId("ticket").textContent = data.ticket;
    show("result");
    updateBoard();
  } catch (error) {
    byId("status").textContent = error.message;
    resetTimer = setTimeout(returnHome, 90000);
  } finally {
    busy = false;
    button.disabled = false;
  }
}

for (const symbol of "0123456789ABCDEF") {
  const digit = document.createElement("button");
  digit.type = "button";
  digit.className = "secondary";
  digit.textContent = symbol;
  digit.onclick = () => {
    if (!busy && byId("code").value.length < 12) byId("code").value += symbol;
  };
  byId("keypad").append(digit);
}
const erase = document.createElement("button");
erase.type = "button";
erase.className = "secondary";
erase.textContent = "Стерти символ";
erase.onclick = () => {
  if (!busy) byId("code").value = byId("code").value.slice(0, -1);
};
byId("keypad").append(erase);

byId("pair").addEventListener("submit", async event => {
  event.preventDefault();
  if (boardPending) return;
  const key = byId("key").value.trim().toLowerCase();
  byId("key").value = "";
  if (!/^[a-f0-9]{64}$/.test(key)) {
    byId("status").textContent = "Перевірте ключ підключення";
    return;
  }
  terminal = key;
  if (await updateBoard(true)) {
    localStorage.setItem(storageKey, terminal);
    show("home");
  } else {
    terminal = "";
  }
});
byId("booked").onclick = () => show("visit");
byId("walk-in").onclick = () => show("walk");
document.querySelectorAll("[data-home]").forEach(button => button.onclick = returnHome);
byId("check-in").addEventListener("submit", event => {
  event.preventDefault();
  const code = byId("code").value.toLowerCase().replace(/[ -]/g, "");
  if (!/^[a-f0-9]{12}$/.test(code)) {
    byId("status").textContent = "Введіть 12 символів коду з талона";
    return;
  }
  requestTicket("check-in", { code }, event.currentTarget.querySelector("button"));
});
byId("take-ticket").onclick = event => {
  walkKey ||= Array.from(crypto.getRandomValues(new Uint8Array(16)), value => value.toString(16).padStart(2, "0")).join("");
  requestTicket("walk-in", { client_key: walkKey }, event.currentTarget);
};
returnHome();
updateBoard();
setInterval(updateBoard, 10000);
