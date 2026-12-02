/* GamingOverlayHost · integración del overlay con el backend PC-98.
   No procesa imagen local: publica los parámetros CRT para que NP2kai los lea. */
(() => {
  "use strict";

  const $ = (selector) => document.querySelector(selector);
  const $$ = (selector) => [...document.querySelectorAll(selector)];
  const API_ROOT = "";
  const params = new URLSearchParams(location.search);
  const gameId = params.get("id") || "";
  const defaults = {
    enabled: true, scanEnabled: true, scan: 28,
    maskEnabled: true, mask: 12, vignetteEnabled: true, vignette: 18,
    glowEnabled: true, glow: 10, curvatureEnabled: false, curvature: 0,
    brightness: 100, contrast: 100
  };
  const settingKeys = Object.keys(defaults);
  let profileScope = "general";
  let activeProfile = { ...defaults };
  let audioTimer = null;
  let applyTimer = null;
  let pollTimer = null;
  let lastAppliedProfile = { ...defaults };
  let apiAvailable = false;

  // Shader Plus: dos shaders independientes del CRT principal. Se guardan
  // aparte (localStorage + mensajes `shaderplus|`) para que activar uno no
  // arrastre los parámetros del otro.
  const spDefaults = {
    mode: 0,
    bdSignal: 3, bdDither: 55, bdRainbow: 60, bdRegion: 1, bdTemp: 0,
    rtMaskType: 2, rtMask: 45, rtCurved: true, rtCurvature: 35,
    rtSignal: 3, rtRegion: 1, rtTemp: 0, rtScan: 35, rtGlow: 35,
    rtVignette: 16, rtTextAuto: 80, rtTextZone: false, rtTextShow: false,
    rtZoneX: 22, rtZoneY: 58, rtZoneW: 56, rtZoneH: 32,
    compare: 0, pixelExact: false
  };
  const spKeys = Object.keys(spDefaults);
  let spState = { ...spDefaults };
  let spTimer = null;

  // Puente nativo del contenedor. Si existe, los controles hablan con el host
  // (shader CRT, volumen y telemetría) en vez de con un backend HTTP.
  const bridge = window.chrome?.webview || null;
  // Dentro del contenedor el host intercepta https://np2local/* y lo resuelve
  // contra el backend del frontend (127.0.0.1:8098); servido por el frontend,
  // la misma ruta es relativa a su origen.
  const API_BASE = bridge ? "https://np2local" : API_ROOT;
  const storageKey = (scope) => "pc98-crt:" + scope + (scope === "game" && gameId ? ":" + gameId : "");

  function readSavedProfile(scope) {
    try {
      const raw = localStorage.getItem(storageKey(scope));
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  }
  function saveSavedProfile(scope, profile) {
    try { localStorage.setItem(storageKey(scope), JSON.stringify(profile)); } catch {}
  }
  function serializeProfile(profile) {
    return "crt|" + settingKeys.map((key) => {
      const value = profile[key];
      return key + "=" + (typeof value === "boolean" ? (value ? 1 : 0) : Number(value));
    }).join("|");
  }

  // ---------- Shader Plus ----------
  const shaderPlusScope = () => (profileScope === "game" && gameId ? "game" : "global");
  const shaderPlusStorageKey = (scope) =>
    "pc98-shaderplus:" + scope + (scope === "game" && gameId ? ":" + gameId : "");

  function readSavedShaderPlus(scope) {
    try {
      const raw = localStorage.getItem(shaderPlusStorageKey(scope));
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  }
  function saveSavedShaderPlus(scope, profile) {
    try { localStorage.setItem(shaderPlusStorageKey(scope), JSON.stringify(profile)); } catch {}
  }
  function serializeShaderPlus(profile) {
    return "shaderplus|" + spKeys.map((key) => {
      const value = profile[key];
      return key + "=" + (typeof value === "boolean" ? (value ? 1 : 0) : Number(value));
    }).join("|");
  }
  function readShaderPlus() {
    const result = { ...spState };
    for (const key of spKeys) {
      const el = document.querySelector(`[data-sp-setting="${key}"]`);
      if (!el) continue;
      if (el.type === "checkbox") result[key] = el.checked;
      else result[key] = Number(el.value);
    }
    return result;
  }
  function updateShaderPlusUI() {
    const activeMode = Number(spState.mode) || 0;
    $$(".sp-card").forEach((card) => {
      const on = Number(card.dataset.spMode) === activeMode;
      card.classList.toggle("active", on);
      const state = card.querySelector(".sp-card-state");
      if (state) state.textContent = on ? "ACTIVO" : "INACTIVO";
    });
    ["best", "retro"].forEach((name, index) => {
      const panel = $("#sp-panel-" + name);
      if (panel) panel.hidden = activeMode !== index + 1;
    });
    const status = $("#spStatus");
    if (status) {
      status.textContent = activeMode === 1 ? "BEST DITHERING"
        : activeMode === 2 ? "RETRO TV FILTER" : "INDEPENDIENTE";
    }
    const curvature = document.querySelector('[data-sp-setting="rtCurvature"]');
    if (curvature) curvature.disabled = !spState.rtCurved;
    // El CRT principal nunca puede estar activo a la vez que Shader Plus.
    if (activeMode !== 0) {
      const enabled = document.querySelector('[data-setting="enabled"]');
      if (enabled && enabled.checked) enabled.checked = false;
    }
  }
  function writeShaderPlus(profile, apply = false) {
    spState = { ...spDefaults, ...(profile || {}) };
    spState.mode = Number(spState.mode) || 0;
    for (const key of spKeys) {
      const el = document.querySelector(`[data-sp-setting="${key}"]`);
      if (!el) continue;
      const value = spState[key];
      if (el.type === "checkbox") el.checked = !!value;
      else if (el.tagName === "SELECT") {
        el.value = typeof value === "boolean" ? (value ? "1" : "0") : String(value);
      } else {
        el.value = value;
        updateSlider(el);
      }
    }
    // El selector "Pantalla" es booleano en el estado y numérico en el DOM.
    spState.rtCurved = !!Number(document.querySelector('[data-sp-setting="rtCurved"]')?.value ?? (spState.rtCurved ? 1 : 0));
    updateShaderPlusUI();
    if (apply) scheduleShaderPlus();
  }
  function scheduleShaderPlus() {
    clearTimeout(spTimer);
    spTimer = setTimeout(() => {
      spState = readShaderPlus();
      saveSavedShaderPlus(shaderPlusScope(), spState);
      if (bridge) bridge.postMessage(serializeShaderPlus(spState));
    }, 70);
  }
  function activateShaderPlus(mode) {
    // Volver a pulsar el shader activo lo desactiva.
    spState.mode = spState.mode === mode ? 0 : mode;
    if (spState.mode !== 0) {
      // Exclusión mutua: apagar el CRT principal y avisar al host.
      const enabled = document.querySelector('[data-setting="enabled"]');
      if (enabled && enabled.checked) {
        enabled.checked = false;
        activeProfile = { ...activeProfile, enabled: false };
        scheduleApply();
      }
    }
    updateShaderPlusUI();
    scheduleShaderPlus();
  }
  function resetShaderPlus() {
    const mode = Number(spState.mode) || 0;
    const next = { ...spState };
    for (const key of spKeys) next[key] = spDefaults[key];
    next.mode = mode;
    writeShaderPlus(next, true);
  }
  function loadShaderPlus() {
    const saved = readSavedShaderPlus(shaderPlusScope());
    if (saved) {
      writeShaderPlus({ ...spDefaults, ...saved }, false);
      if (bridge) bridge.postMessage(serializeShaderPlus(spState));
      return;
    }
    writeShaderPlus(spDefaults, false);
    if (bridge) bridge.postMessage("shaderplus-request");
  }

  async function request(path, options = {}) {
    const base = /^https?:$/i.test(location.protocol) ? new URL(API_BASE + path, location.href).href : (API_BASE + path);
    const response = await fetch(base, {
      cache: "no-store",
      ...options,
      headers: { "Content-Type": "application/json", ...(options.headers || {}) }
    });
    const payload = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(payload.error || `HTTP ${response.status}`);
    return payload;
  }
  const get = (path) => request(path);
  const post = (path, body) => request(path, { method: "POST", body: JSON.stringify(body) });

  const adjustmentHint = "Vista de ajuste: suelta el control para aplicar al juego.";
  function setStatus(message, state = "neutral") {
    const el = $("#shaderStatus");
    if (!el) return;
    // Texto fijo; solo se añade detalle si es un error.
    el.textContent = state === "error" && message ? adjustmentHint + " " + message : adjustmentHint;
    el.dataset.state = state;
  }
  function readProfile() {
    const result = { ...activeProfile };
    for (const key of settingKeys) {
      const el = document.querySelector(`[data-setting="${key}"]`);
      if (!el) continue;
      result[key] = el.type === "checkbox" ? el.checked : Number(el.value);
    }
    return result;
  }
  function setSliderFill(input) {
    const min = Number(input.min || 0);
    const max = Number(input.max || 100);
    const value = Number(input.value);
    const percent = max > min ? Math.max(0, Math.min(100, (value - min) / (max - min) * 100)) : 0;
    input.style.setProperty("--range-progress", percent + "%");
  }
  function updateSlider(input) {
    setSliderFill(input);
    const key = input.dataset.setting;
    const value = input.value;
    const output = input.closest(".range-line, .range-row, .zone-cell")?.querySelector("output");
    if (output) output.textContent = value + "%";
    if (key === "volume") {
      $("#audioMiniValue").textContent = value + "%";
      $("#audioOutput").textContent = value + "%";
    }
  }
  function writeProfile(profile, apply = false) {
    activeProfile = { ...defaults, ...(profile || {}) };
    for (const key of settingKeys) {
      const input = document.querySelector(`[data-setting="${key}"]`);
      if (!input) continue;
      if (input.type === "checkbox") input.checked = !!activeProfile[key];
      else input.value = activeProfile[key];
      updateSlider(input);
    }
    // Si Shader Plus está activo, el CRT principal debe seguir apagado en la
    // interfaz aunque el host acabe de anunciar su perfil.
    updateShaderPlusUI();
    if (apply) scheduleApply();
  }
  function selectedProfile() {
    return profileScope === "game" ? "game" : "global";
  }
  function currentGameId() {
    return gameId;
  }
  async function loadProfile() {
    if (bridge) {
      const scope = gameId ? profileScope : "general";
      const saved = readSavedProfile(scope === "game" ? "game" : "global");
      if (saved) {
        writeProfile({ ...defaults, ...saved }, false);
        lastAppliedProfile = { ...activeProfile };
        bridge.postMessage(serializeProfile(activeProfile));
        setStatus("Perfil guardado aplicado al contenedor.", "success");
      } else {
        bridge.postMessage("crt-request");
      }
      apiAvailable = true;
      const gameTab = $("#gameProfileTab");
      if (gameTab) {
        gameTab.disabled = !gameId;
        gameTab.title = gameId ? "Editar perfil de este juego" : "El host aún no proporciona el ID del juego";
      }
      const selected = document.querySelector(`[data-profile="${profileScope}"]`);
      $$(".profile-tab").forEach((tab) => tab.classList.toggle("active", tab === selected));
      return;
    }
    const query = currentGameId() ? "?id=" + encodeURIComponent(currentGameId()) : "";
    const data = await get("/api/shader" + query);
    if (!data.ok) throw new Error(data.error || "No se pudo leer el perfil CRT");
    const profiles = data.profiles || {};
    activeProfile = { ...defaults, ...(data.active || profiles.global || {}) };
    if (gameId && profiles.games && profiles.games[gameId]) {
      profileScope = "game";
      activeProfile = { ...defaults, ...profiles.games[gameId] };
    }
    writeProfile(activeProfile, false);
    lastAppliedProfile = { ...activeProfile };
    const gameTab = $("#gameProfileTab");
    if (gameTab) {
      gameTab.disabled = !gameId;
      gameTab.title = gameId ? "Editar perfil de este juego" : "El host aún no proporciona el ID del juego";
    }
    const selected = document.querySelector(`[data-profile="${profileScope}"]`);
    $$(".profile-tab").forEach((tab) => tab.classList.toggle("active", tab === selected));
    setStatus("Perfil CRT cargado desde el backend.", "success");
  }
  function scheduleApply() {
    clearTimeout(applyTimer);
    setStatus("Aplicando cambios CRT…", "pending");
    applyTimer = setTimeout(async () => {
      const profile = readProfile();
      if (bridge) {
        bridge.postMessage(serializeProfile(profile));
        lastAppliedProfile = { ...profile };
        setStatus("Cambios aplicados al contenedor.", "success");
        return;
      }
      try {
        const data = await post("/api/shader/apply", {
          id: currentGameId(),
          profile: readProfile()
        });
        if (!data.ok) throw new Error(data.error || "No se pudo aplicar CRT");
        if (data.applied) {
          lastAppliedProfile = readProfile();
          setStatus("Cambios aplicados a NP2kai.", "success");
        }
        else setStatus(data.message || "Ajustes preparados; esperando a que NP2kai esté activo.", "pending");
      } catch {
        setStatus("", "neutral");
      }
    }, 85);
  }
  async function saveProfile() {
    const id = currentGameId();
    if (profileScope === "game" && !id) {
      setStatus("El host no ha proporcionado el ID del juego; guarda como perfil general.", "error");
      return;
    }
    if (bridge) {
      saveSavedProfile(selectedProfile(), readProfile());
      setStatus("Perfil guardado en el contenedor.", "success");
      return;
    }
    try {
      const data = await post("/api/shader", {
        scope: selectedProfile(), id, profile: readProfile()
      });
      if (!data.ok) throw new Error(data.error || "No se pudo guardar");
      activeProfile = readProfile();
      setStatus(data.applied ? "Perfil guardado y enviado a NP2kai." : "Perfil guardado. Se aplicará al iniciar NP2kai.", "success");
    } catch {
      setStatus("", "neutral");
    }
  }
  function exportProfile() {
    const payload = {
      format: "pc98-shader-profile",
      version: 1,
      name: $("#profileName")?.value || "Mi perfil CRT",
      scope: selectedProfile(),
      profile: readProfile()
    };
    const blob = new Blob([JSON.stringify(payload, null, 2)], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = "perfil-crt.json";
    anchor.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
  function importProfile(file) {
    if (!file) return;
    const reader = new FileReader();
    reader.onload = async () => {
      try {
        const parsed = JSON.parse(reader.result);
        const profile = parsed && typeof parsed === "object" ? (parsed.profile || parsed) : null;
        if (!profile || typeof profile !== "object" || Array.isArray(profile)) throw new Error("El JSON no contiene un perfil válido.");
        const clean = {};
        for (const key of settingKeys) if (key in profile) clean[key] = profile[key];
        writeProfile({ ...defaults, ...clean }, false);
        await saveProfile();
        scheduleApply();
      } catch (error) {
        setStatus("No se pudo importar el perfil: " + error.message, "error");
      }
    };
    reader.readAsText(file);
  }
  async function loadAudio() {
    if (bridge) {
      bridge.postMessage("audio-request");
      return;
    }
    try {
      const data = await get("/api/audio");
      if (!data.ok) throw new Error(data.error || "Audio no disponible");
      const input = document.querySelector('[data-setting="volume"]');
      if (input && Number.isFinite(Number(data.volume))) {
        input.value = data.volume;
        updateSlider(input);
      }
      const status = $("#audioStatus");
      if (status) status.textContent = data.muted ? "Audio silenciado" : "Volumen de NP2kai conectado";
    } catch {
      const status = $("#audioStatus");
      if (status) status.textContent = "";
    }
  }
  function scheduleVolume(input) {
    clearTimeout(audioTimer);
    audioTimer = setTimeout(async () => {
      if (bridge) {
        bridge.postMessage("audio|volume=" + Number(input.value) + "|muted=0");
        $("#audioStatus").textContent = "Volumen aplicado a NP2kai";
        return;
      }
      try {
        const data = await post("/api/audio", { volume: Number(input.value) });
        if (!data.ok) throw new Error(data.error || "No se pudo cambiar el volumen");
        $("#audioStatus").textContent = data.muted ? "Audio silenciado" : "Volumen aplicado a NP2kai";
      } catch {
        $("#audioStatus").textContent = "";
      }
    }, 120);
  }
  function formatRam(mb) {
    if (!Number.isFinite(Number(mb))) return "—";
    const value = Number(mb);
    return value >= 1024 ? (value / 1024).toFixed(1) + '<span> GB</span>' : Math.round(value) + '<span> MB</span>';
  }
  async function pollTelemetry() {
    if (bridge) return; // el host empuja la telemetría cada segundo
    try {
      const data = await get("/api/proc");
      const running = !!data.running;
      $("#gameStatus").textContent = running ? "● EN JUEGO" : "● NP2KAI DETENIDO";
      $("#metricFps").textContent = data.fps != null && Number.isFinite(Number(data.fps)) ? Math.round(Number(data.fps)) : "—";
      $("#metricCpu").innerHTML = data.cpu != null && Number.isFinite(Number(data.cpu)) ? Number(data.cpu).toFixed(1) + '<span>%</span>' : "—";
      $("#metricRam").innerHTML = data.ram != null ? formatRam(data.ram) : "—";
    } catch {
      $("#gameStatus").textContent = "● SIN CONEXIÓN";
    }
  }

  function applyTelemetry(data) {
    $("#gameStatus").textContent = data.running ? "● EN JUEGO" : "● NP2KAI DETENIDO";
    $("#metricFps").textContent = data.fps != null && Number.isFinite(Number(data.fps)) ? Math.round(Number(data.fps)) : "—";
    $("#metricCpu").innerHTML = data.cpu != null && Number.isFinite(Number(data.cpu)) ? Number(data.cpu).toFixed(1) + '<span>%</span>' : "—";
    $("#metricRam").innerHTML = data.ram != null ? formatRam(data.ram) : "—";
  }

  if (bridge) {
    bridge.addEventListener("message", (event) => {
      const data = event.data;
      if (!data || typeof data !== "object" || !data.type) return;
      if (data.type === "crt" && data.profile) {
        // Un perfil guardado por el usuario manda sobre el valor por defecto
        // que anuncia el host al navegar.
        if (readSavedProfile(profileScope === "game" && gameId ? "game" : "global")) return;
        writeProfile({ ...defaults, ...data.profile }, false);
        lastAppliedProfile = { ...activeProfile };
        apiAvailable = true;
        setStatus("Contenedor conectado.", "success");
      } else if (data.type === "shaderplus" && data.profile) {
        // Igual que el CRT: el estado guardado del usuario manda sobre el eco
        // inicial del host.
        if (readSavedShaderPlus(shaderPlusScope())) return;
        writeShaderPlus({ ...spDefaults, ...data.profile }, false);
      } else if (data.type === "audio") {
        const input = document.querySelector('[data-setting="volume"]');
        if (input && Number.isFinite(Number(data.volume))) {
          input.value = data.volume;
          updateSlider(input);
        }
        const status = $("#audioStatus");
        if (status) status.textContent = data.muted ? "Audio silenciado" : "Volumen de NP2kai conectado";
      } else if (data.type === "telemetry") {
        applyTelemetry(data);
      } else if (data.type === "savestate") {
        // Las ranuras cambiaron en NP2kai (guardado desde el menú, el
        // frontend o el propio overlay).
        saveState = normalizeSaveState(data);
        renderSlots(saveState);
        setSaveStatus(saveState.running ? SAVE_STATUS_RUNNING : SAVE_STATUS_STOPPED);
      } else if (data.type === "savestate-result") {
        setSaveStatus(data.message || (data.ok ? "Comando enviado a NP2kai." : "Operación fallida"));
      }
    });
  }

  $$(".profile-tab").forEach((tab) => tab.addEventListener("click", async () => {
    if (tab.disabled) return;
    profileScope = tab.dataset.profile;
    $$(".profile-tab").forEach((item) => item.classList.toggle("active", item === tab));
    try {
      if (bridge) {
        const saved = readSavedProfile(profileScope === "game" && gameId ? "game" : "global");
        writeProfile(saved ? { ...defaults, ...saved } : defaults, true);
        return;
      }
      if (profileScope === "game" && gameId) {
        const data = await get("/api/shader?id=" + encodeURIComponent(gameId));
        writeProfile(data.profiles?.games?.[gameId] || defaults, true);
      } else {
        const data = await get("/api/shader");
        writeProfile(data.profiles?.global || defaults, true);
      }
    } catch {
      setStatus("", "neutral");
    }
  }));
  $$('input[type="range"][data-setting]').forEach((input) => {
    input.addEventListener("input", () => {
      updateSlider(input);
      if (input.dataset.setting === "volume") scheduleVolume(input);
      else setStatus("", "pending"); // El aviso permanente ya está visible; no repetirlo durante el arrastre.
    });
    input.addEventListener("change", () => {
      if (input.dataset.setting !== "volume") scheduleApply();
    });
  });
  $$('input[type="checkbox"][data-setting]').forEach((input) => {
    input.addEventListener("change", scheduleApply);
  });

  // Activar el CRT principal desactiva cualquier shader de Shader Plus.
  const mainEnabled = document.querySelector('[data-setting="enabled"]');
  if (mainEnabled) {
    mainEnabled.addEventListener("change", () => {
      if (mainEnabled.checked && spState.mode !== 0) {
        spState.mode = 0;
        updateShaderPlusUI();
        scheduleShaderPlus();
      }
    });
  }

  // ---------- Shader Plus: controles ----------
  $$(".sp-card").forEach((card) => {
    card.addEventListener("click", () => activateShaderPlus(Number(card.dataset.spMode)));
  });
  $$("[data-sp-setting]").forEach((input) => {
    if (input.type === "range") {
      input.addEventListener("input", () => updateSlider(input));
    }
    input.addEventListener("change", () => {
      spState = readShaderPlus();
      updateShaderPlusUI();
      scheduleShaderPlus();
    });
  });
  $("#spReset")?.addEventListener("click", resetShaderPlus);

  $("#exportProfile").addEventListener("click", exportProfile);
  $("#importProfile").addEventListener("click", () => $("#profileFile").click());
  $("#profileFile").addEventListener("change", (event) => importProfile(event.target.files?.[0]));
  $("#saveProfile").addEventListener("click", saveProfile);
  $("#resetAll").addEventListener("click", () => {
    writeProfile(defaults, true);
    resetShaderPlus();
  });
  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape") return;
    clearTimeout(applyTimer);
    writeProfile(lastAppliedProfile, false);
    setStatus("Cambios descartados; se restauró el último perfil aplicado.", "neutral");
  });
  $("#closePanel").addEventListener("click", () => window.chrome?.webview?.postMessage("overlay-close"));
  $(".icon-btn").addEventListener("click", () => window.chrome?.webview?.postMessage("overlay-close"));

  function publishOverlayHitRect() {
    const panel = $(".overlay");
    if (!panel || !window.chrome?.webview) return;
    const rect = panel.getBoundingClientRect();
    const scale = window.devicePixelRatio || 1;
    const values = [
      Math.round(rect.left * scale),
      Math.round(rect.top * scale),
      Math.round(rect.right * scale),
      Math.round(rect.bottom * scale)
    ];
    window.chrome.webview.postMessage("overlay-hitbox|" + values.join("|"));
  }
  const overlayPanel = $(".overlay");
  if (overlayPanel && typeof ResizeObserver !== "undefined") {
    new ResizeObserver(publishOverlayHitRect).observe(overlayPanel);
  }
  overlayPanel?.addEventListener("transitionend", publishOverlayHitRect);
  $("#side-left").addEventListener("change", publishOverlayHitRect);
  $("#side-right").addEventListener("change", publishOverlayHitRect);
  window.addEventListener("resize", publishOverlayHitRect);
  publishOverlayHitRect();

  // ---------- Pestañas ----------
  function showTab(name) {
    $$(".tab").forEach((t) => {
      const on = t.dataset.tab === name;
      t.classList.toggle("active", on);
      t.setAttribute("aria-selected", String(on));
    });
    $$(".tab-panel").forEach((p) => p.classList.toggle("active", p.id === "panel-" + name));
    $(".overlay").dataset.tab = name;
    if (name === "save") loadSlots();
    if (name === "library") loadLibrary();
    publishOverlayHitRect();
  }
  $$(".tab").forEach((t) => t.addEventListener("click", () => showTab(t.dataset.tab)));

  // ---------- Save State ----------
  // El host (contenedor) y el frontend leen los mismos archivos .S00–.S09 de
  // NP2kai, así que las dos interfaces muestran lo mismo. Dentro del contenedor
  // el estado llega por mensaje y las acciones se envían al host; fuera de él se
  // usa el backend HTTP del frontend (/api/states y /api/state/*).
  const SAVE_STATUS_RUNNING = "NP2kai detectado · Ranuras nativas .S00–.S09";
  const SAVE_STATUS_STOPPED =
    "NP2kai no está ejecutándose · inicia un juego para guardar o cargar";
  let saveState = null;

  function normalizeSaveState(data) {
    if (!data) return { running: false, slots: [] };
    return {
      running: !!(data.running ?? data.emulator_running),
      slots: (data.slots || []).map((x) => ({
        slot: Number(x.slot),
        exists: !!(x.exists ?? x.occupied),
        modified: Number(x.modified) || 0,
        bytes: Number(x.bytes) || 0
      }))
    };
  }

  function saveSlotDate(slot) {
    if (!slot.modified) return "";
    // Mismo formato que la vista Save State del frontend.
    return new Date(slot.modified * 1000).toLocaleString("es-ES", {
      dateStyle: "medium", timeStyle: "short"
    });
  }

  function renderSlots(data) {
    const grid = $("#slotGrid");
    if (!grid) return;
    grid.replaceChildren();
    for (let i = 0; i < 10; i++) {
      const s = (data.slots || []).find((x) => x.slot === i) || {};
      const card = document.createElement("div");
      card.className = "slot-card";
      const top = document.createElement("div"); top.className = "slot-top";
      const name = document.createElement("strong"); name.textContent = "Ranura " + i;
      const badge = document.createElement("span");
      badge.className = "slot-badge" + (s.exists ? " full" : "");
      badge.textContent = s.exists ? "● Ocupada" : "○ Vacía";
      top.append(name, badge);
      const info = document.createElement("div"); info.className = "slot-info";
      const size = s.bytes ? (s.bytes / 1048576).toFixed(2) + " MB" : "";
      const detail = [saveSlotDate(s), size].filter(Boolean).join(" · ");
      info.textContent = s.exists ? (detail || "Partida guardada") : "Sin partida guardada";
      const actions = document.createElement("div"); actions.className = "slot-actions";
      const save = document.createElement("button"); save.className = "secondary-btn"; save.textContent = "Guardar";
      const load = document.createElement("button"); load.className = "secondary-btn"; load.textContent = "Cargar";
      save.disabled = !data.running;
      load.disabled = !data.running || !s.exists;
      save.addEventListener("click", () => slotAction("save", i));
      load.addEventListener("click", () => slotAction("load", i));
      actions.append(save, load);
      card.append(top, info, actions);
      grid.append(card);
    }
  }

  function setSaveStatus(message) {
    const status = $("#slotStatus");
    if (status) status.textContent = message;
  }

  async function loadSlots() {
    if (bridge) {
      if (saveState) renderSlots(saveState);
      else setSaveStatus("Consultando las ranuras de NP2kai…");
      bridge.postMessage("savestate-request");
      return;
    }
    let data = { running: false, slots: [] };
    try { data = normalizeSaveState(await get("/api/states")); } catch {}
    setSaveStatus(data.running ? SAVE_STATUS_RUNNING : SAVE_STATUS_STOPPED);
    renderSlots(data);
  }

  async function slotAction(action, slot) {
    if (bridge) {
      setSaveStatus(action === "save"
        ? "Guardando en la ranura " + slot + "…"
        : "Cargando la ranura " + slot + "…");
      bridge.postMessage("savestate|action=" + action + "|slot=" + slot);
      return;
    }
    try {
      const data = await post("/api/state/" + action, { slot });
      if (!data.ok) throw new Error(data.error || "Operación fallida");
      setSaveStatus(data.message || "Comando enviado a NP2kai.");
      loadSlots();
    } catch (e) { setSaveStatus(e.message); }
  }
  $("#refreshSlots").addEventListener("click", loadSlots);

  // ---------- Biblioteca ----------
  // Misma vista dentro del contenedor (puente np2local) y servida por el
  // frontend (rutas relativas). Un clic selecciona; doble clic inicia el
  // juego: en caliente si NP2kai ya corre, arrancándolo si está cerrado.
  let libraryGames = [];
  let libraryRecents = [];
  let libraryRecentsTs = {};
  let libraryShowAll = false;
  let librarySelected = "";
  let libraryBusy = false;
  let libraryLoading = false;

  function setLibraryStatus(message, state = "neutral") {
    const el = $("#libraryStatus");
    if (!el) return;
    el.textContent = message || "";
    el.dataset.state = state;
  }

  function relativeTime(seconds) {
    if (!seconds) return "";
    const diff = Math.max(0, Math.floor(Date.now() / 1000 - seconds));
    if (diff < 60) return "ahora mismo";
    if (diff < 3600) return "hace " + Math.floor(diff / 60) + " min";
    if (diff < 86400) return "hace " + Math.floor(diff / 3600) + " h";
    const days = Math.floor(diff / 86400);
    return "hace " + days + (days === 1 ? " día" : " días");
  }

  function gameCard(game, when) {
    const card = document.createElement("div");
    card.className = "game-card";
    card.tabIndex = 0;
    card.dataset.id = game.id;
    card.classList.toggle("selected", game.id === librarySelected);

    const cover = document.createElement("div");
    cover.className = "game-cover";
    if (game.img) {
      const img = document.createElement("img");
      img.alt = "";
      img.loading = "lazy";
      img.src = API_BASE + game.img;
      cover.append(img);
    } else {
      cover.style.background = game.c || "#2d333c";
      cover.textContent = (game.t || game.n || "?").slice(0, 6);
    }

    const box = document.createElement("div");
    box.className = "game-text";
    const title = document.createElement("strong");
    title.textContent = game.n || game.id;
    box.append(title);
    if (when) {
      const small = document.createElement("small");
      small.textContent = "(" + when + ")";
      box.append(small);
    }
    card.append(cover, box);
    card.addEventListener("click", () => selectGame(game.id));
    card.addEventListener("dblclick", () => playGame(game));
    card.addEventListener("keydown", (event) => {
      if (event.key === "Enter") playGame(game);
    });
    return card;
  }

  function selectGame(id) {
    librarySelected = id;
    $$(".game-card").forEach((card) => card.classList.toggle("selected", card.dataset.id === id));
  }

  function renderLibrary() {
    const byId = new Map(libraryGames.map((g) => [g.id, g]));
    // Misma vista que el frontend: los tres ultimos jugados.
    const recentGames = libraryRecents.map((id) => byId.get(id)).filter(Boolean).slice(0, 3);
    const fallback = ["3 h atr\u00e1s", "1 d\u00eda atr\u00e1s", "2 d\u00edas atr\u00e1s"];

    const recentList = $("#recentList");
    if (recentList) {
      recentList.replaceChildren();
      if (recentGames.length) {
        recentGames.forEach((game, index) => {
          const ts = libraryRecentsTs[game.id];
          const when = ts ? relativeTime(ts) : (fallback[index] || "hace poco");
          recentList.append(gameCard(game, when));
        });
      } else {
        const empty = document.createElement("p");
        empty.className = "helper";
        empty.textContent = "Todavía no hay juegos recientes.";
        recentList.append(empty);
      }
    }

    const list = $("#gameList");
    if (list) {
      list.replaceChildren();
      libraryGames.forEach((game) => list.append(gameCard(game, "")));
      list.hidden = !libraryShowAll;
    }

    const toggle = $("#libraryToggle");
    if (toggle) {
      toggle.textContent = libraryShowAll ? "Ver recientes ←" : "Ver todos →";
      toggle.hidden = libraryGames.length <= recentGames.length;
    }
  }

  async function loadLibrary() {
    if (libraryLoading) return;
    libraryLoading = true;
    setLibraryStatus("Leyendo la biblioteca…");
    try {
      const data = await get("/api/games");
      libraryGames = Array.isArray(data.games) ? data.games : [];
      libraryRecents = Array.isArray(data.recents) ? data.recents : [];
      libraryRecentsTs = data.recents_ts || {};
      if (!librarySelected || !libraryGames.some((game) => game.id === librarySelected)) {
        librarySelected = (libraryGames[0] || {}).id || "";
      }
      renderLibrary();
      setLibraryStatus(libraryGames.length ? "" : "No hay juegos en la carpeta del frontend.");
    } catch (error) {
      libraryGames = [];
      libraryRecents = [];
      renderLibrary();
      setLibraryStatus("No se pudo leer la biblioteca: " + error.message, "error");
    } finally {
      libraryLoading = false;
    }
  }

  async function playGame(game) {
    if (!game || libraryBusy) return;
    libraryBusy = true;
    setLibraryStatus("Iniciando " + game.n + "…");
    try {
      const result = await post("/api/play", { id: game.id });
      if (!result || !result.ok) {
        throw new Error((result && result.error) || "No se pudo iniciar el juego.");
      }
      libraryRecents = [game.id, ...libraryRecents.filter((id) => id !== game.id)].slice(0, 12);
      libraryRecentsTs[game.id] = Math.floor(Date.now() / 1000);
      libraryShowAll = false;
      renderLibrary();
      selectGame(game.id);
      setLibraryStatus((result.hot ? "Cambiando a " : "Iniciando ") + game.n + "…", "ok");
      // El juego ocupa la ventana: se oculta el panel para verlo.
      if (bridge) setTimeout(() => bridge.postMessage("overlay-close"), 900);
    } catch (error) {
      setLibraryStatus(error.message, "error");
    } finally {
      libraryBusy = false;
    }
  }

  $("#libraryToggle")?.addEventListener("click", () => {
    libraryShowAll = !libraryShowAll;
    renderLibrary();
  });

  async function initialize() {
    $$('input[type="range"]').forEach(updateSlider);
    writeShaderPlus(spDefaults, false);
    try {
      await loadProfile();
      apiAvailable = true;
    } catch {
      setStatus("", "neutral");
    }
    loadShaderPlus();
    if (bridge) {
      loadAudio();
    } else {
      await Promise.allSettled([loadAudio(), pollTelemetry()]);
    }
    pollTimer = setInterval(() => {
      if (bridge) return;
      pollTelemetry();
      if (!apiAvailable) loadProfile().then(() => { apiAvailable = true; }).catch(() => {});
    }, 1500);
  }
  window.addEventListener("beforeunload", () => {
    clearTimeout(applyTimer);
    clearTimeout(spTimer);
    clearInterval(pollTimer);
  });
  initialize();
})();
