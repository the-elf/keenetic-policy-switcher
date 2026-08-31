"use strict";

const AUTO_REFRESH_MS = 15000;

const state = {
  policies: [], // [{id, name}]
  devices: [],  // [{mac, name, ip, online, policy_id, favorite}]
  othersOpen: false, // whether the "other devices" <details> was expanded by the user
};

const elements = {
  list: document.getElementById("device-list"),
  loading: document.getElementById("loading"),
  offlineBanner: document.getElementById("offline-banner"),
  refreshBtn: document.getElementById("refresh-btn"),
  toastContainer: document.getElementById("toast-container"),
  cardTemplate: document.getElementById("device-card-template"),
};

async function fetchJSON(url, options) {
  const res = await fetch(url, options);
  let body = null;
  try {
    body = await res.json();
  } catch (_) {
    // body can be empty on a network error — that's an error too, handled below
  }
  if (!res.ok) {
    const message = (body && body.error) || `HTTP ${res.status}`;
    throw new Error(message);
  }
  return body;
}

function showToast(message, kind) {
  const toast = document.createElement("div");
  toast.className = "toast" + (kind ? ` toast--${kind}` : "");
  toast.textContent = message;
  elements.toastContainer.appendChild(toast);
  setTimeout(() => toast.remove(), 3500);
}

function policyName(policyId) {
  const p = state.policies.find((p) => p.id === policyId);
  return p ? p.name : policyId;
}

function renderDevices() {
  elements.list.innerHTML = "";

  if (state.devices.length === 0) {
    const hint = document.createElement("p");
    hint.className = "hint";
    hint.textContent = "No devices found.";
    elements.list.appendChild(hint);
    return;
  }

  const favorites = state.devices.filter((d) => d.favorite);
  const others = state.devices.filter((d) => !d.favorite);

  // No favorites set yet: show the flat list, same as before this feature
  // existed — nothing to hide behind a dropdown on a fresh install.
  if (favorites.length === 0) {
    for (const device of others) {
      elements.list.appendChild(renderDeviceCard(device));
    }
    return;
  }

  for (const device of favorites) {
    elements.list.appendChild(renderDeviceCard(device));
  }

  if (others.length > 0) {
    const details = document.createElement("details");
    details.className = "other-devices";
    details.open = state.othersOpen;
    details.addEventListener("toggle", () => {
      state.othersOpen = details.open;
    });

    const summary = document.createElement("summary");
    summary.textContent = `Other devices (${others.length})`;
    details.appendChild(summary);

    for (const device of others) {
      details.appendChild(renderDeviceCard(device));
    }
    elements.list.appendChild(details);
  }
}

// deviceType guesses an icon category from the host name: the router
// doesn't expose a device type (see docs/api-notes.md), so we work with
// what we have — the DHCP/admin-panel name. An unrecognized name falls
// back to a neutral icon.
const DEVICE_TYPE_PATTERNS = [
  ["phone", /iphone|android|phone|pixel|galaxy|redmi|xiaomi|honor/i],
  ["tv", /\btv\b|roku|chromecast|firestick|appletv|smart-?tv/i],
  ["laptop", /macbook|laptop|notebook|thinkpad|imac|desktop|\bpc\b/i],
];

function deviceType(device) {
  const haystack = `${device.name || ""} ${device.mac || ""}`;
  for (const [type, pattern] of DEVICE_TYPE_PATTERNS) {
    if (pattern.test(haystack)) {
      return type;
    }
  }
  return "device";
}

function renderDeviceCard(device) {
  const node = elements.cardTemplate.content.cloneNode(true);
  const card = node.querySelector(".device-card");
  const favoriteBtn = node.querySelector(".device-card__favorite");
  const status = node.querySelector(".device-card__status");
  const name = node.querySelector(".device-card__name");
  const editNameBtn = node.querySelector(".device-card__edit-name");
  const nameInput = node.querySelector(".device-card__name-input");
  const meta = node.querySelector(".device-card__meta");
  const select = node.querySelector(".device-card__policy");
  const icon = node.querySelector(".device-card__icon use");

  icon.setAttribute("href", `#icon-${deviceType(device)}`);
  card.dataset.mac = device.mac;
  status.classList.toggle("device-card__status--online", device.online);
  status.title = device.online ? "online" : "offline";
  name.textContent = device.name || device.mac;
  meta.textContent = `${device.ip} · ${device.mac}`;

  favoriteBtn.classList.toggle("device-card__favorite--active", device.favorite);
  favoriteBtn.setAttribute("aria-pressed", device.favorite ? "true" : "false");
  favoriteBtn.addEventListener("click", () => onFavoriteToggle(device, favoriteBtn));

  editNameBtn.addEventListener("click", () => beginRenameDevice(device, name, editNameBtn, nameInput));

  for (const policy of state.policies) {
    const option = document.createElement("option");
    option.value = policy.id;
    option.textContent = policy.name;
    select.appendChild(option);
  }
  select.value = device.policy_id;

  select.addEventListener("change", () => onPolicyChange(device, select));

  return node;
}

async function onFavoriteToggle(device, button) {
  const newValue = !device.favorite;

  button.disabled = true;
  try {
    const result = await fetchJSON(`/api/devices/${encodeURIComponent(device.mac)}/favorite`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ favorite: newValue }),
    });
    device.favorite = result.favorite;
    renderDevices();
  } catch (err) {
    showToast(`Failed to update favorite: ${err.message}`, "error");
    button.disabled = false;
  }
}

function beginRenameDevice(device, nameEl, editBtn, input) {
  input.value = device.name || device.mac;
  nameEl.hidden = true;
  editBtn.hidden = true;
  input.hidden = false;
  input.focus();
  input.select();

  const finish = (commit) => {
    input.removeEventListener("keydown", onKeydown);
    input.removeEventListener("blur", onBlur);
    if (commit) {
      onRenameDevice(device, input.value, nameEl, editBtn, input);
    } else {
      nameEl.hidden = false;
      editBtn.hidden = false;
      input.hidden = true;
    }
  };
  const onKeydown = (e) => {
    if (e.key === "Enter") finish(true);
    if (e.key === "Escape") finish(false);
  };
  const onBlur = () => finish(true);
  input.addEventListener("keydown", onKeydown);
  input.addEventListener("blur", onBlur);
}

async function onRenameDevice(device, rawValue, nameEl, editBtn, input) {
  const newName = rawValue.trim();
  if (newName === "" || newName === device.name) {
    nameEl.hidden = false;
    editBtn.hidden = false;
    input.hidden = true;
    return;
  }

  input.disabled = true;
  try {
    const result = await fetchJSON(`/api/devices/${encodeURIComponent(device.mac)}/name`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ name: newName }),
    });
    device.name = result.name;
    showToast("Device renamed", "success");
    renderDevices();
  } catch (err) {
    showToast(`Failed to rename device: ${err.message}`, "error");
    nameEl.hidden = false;
    editBtn.hidden = false;
    input.hidden = true;
    input.disabled = false;
  }
}

async function onPolicyChange(device, select) {
  const previousValue = device.policy_id;
  const newValue = select.value;

  select.disabled = true;
  try {
    const result = await fetchJSON(`/api/devices/${encodeURIComponent(device.mac)}/policy`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ policy_id: newValue }),
    });
    device.policy_id = result.policy_id;
    showToast(`Policy changed and saved: ${policyName(result.policy_id)}`, "success");
  } catch (err) {
    select.value = previousValue;
    showToast(`Failed to change policy: ${err.message}`, "error");
  } finally {
    select.disabled = false;
  }
}

async function loadAll({ silent } = {}) {
  if (!silent) {
    elements.loading.hidden = false;
  }

  // allSettled, not all: when the router is unreachable, /api/policies
  // answers 502 while /api/devices answers 200 with router_online:false.
  // With Promise.all, the first rejection would cancel the second, and the
  // "router offline" banner would never show — exactly the scenario it
  // exists for (spec §7.5).
  const [policiesRes, devicesRes] = await Promise.allSettled([
    fetchJSON("/api/policies"),
    fetchJSON("/api/devices"),
  ]);

  if (policiesRes.status === "fulfilled") {
    state.policies = policiesRes.value.policies || [];
  }

  let routerOnline = false;
  if (devicesRes.status === "fulfilled") {
    routerOnline = devicesRes.value.router_online !== false;
    // When the router is unreachable the list comes back empty — don't let
    // it wipe the last known data; the banner already warns about this.
    if (routerOnline) {
      state.devices = devicesRes.value.devices || [];
    }
  }

  elements.offlineBanner.hidden = routerOnline;
  elements.loading.hidden = true;
  renderDevices();

  const failure = [policiesRes, devicesRes].find((r) => r.status === "rejected");
  if (failure && !silent && routerOnline) {
    showToast(`Failed to load data: ${failure.reason.message}`, "error");
  }
}

async function refresh() {
  elements.refreshBtn.classList.add("spinning");
  try {
    await loadAll();
  } finally {
    elements.refreshBtn.classList.remove("spinning");
  }
}

elements.refreshBtn.addEventListener("click", refresh);

loadAll();
setInterval(() => loadAll({ silent: true }), AUTO_REFRESH_MS);
