const $ = id => document.getElementById(id);
let mode = "automatic";
const values = { root: "", games: "", exe: "", ini: "" };
const message = (text, error = false) => { $("message").textContent = text; $("message").classList.toggle("error", error); };
function refresh() {
  $("form-title").textContent = mode === "automatic" ? "Instalación automática" : "Instalación manual";
  $("manual-fields").classList.toggle("hidden", mode !== "manual");
  $("continue").textContent = mode === "automatic" ? "GUARDAR CONFIGURACIÓN  →" : "GUARDAR CONFIGURACIÓN  →";
  const anyComponent = ["frontend", "emulator", "container"].some(id => $(id).checked);\n  const ready = !!values.root && !!values.games && (mode !== "manual" || (!!values.exe && !!values.ini && anyComponent));
  $("continue").disabled = !ready;
  message(ready ? "Rutas seleccionadas. Puedes guardar la configuración." : "Completa las rutas requeridas para continuar.");
}
document.querySelectorAll(".mode-card").forEach(card => card.addEventListener("click", () => {
  mode = card.dataset.mode;
  document.querySelectorAll(".mode-card").forEach(item => item.classList.toggle("selected", item === card));
  refresh();
}));
document.querySelectorAll("[data-pick]").forEach(button => button.addEventListener("click", async () => {
  const kind = button.dataset.pick;
  try {
    const picked = kind === "exe" || kind === "ini" ? await window.auditor.pickFile(kind) : await window.auditor.pickFolder(kind === "root" ? "Carpeta raíz de Bento" : "Biblioteca de juegos");
    if (picked) { values[kind] = picked; $(kind).value = picked; refresh(); }
  } catch (error) { message(error.message, true); }
}));
$("continue").addEventListener("click", async () => {
  $("continue").disabled = true;
  message("Guardando la ruta de la biblioteca y verificando la configuración…");
  try {
    const result = await window.auditor.saveLibrary({ mode, root: values.root, games: values.games, exe: values.exe });
    message("Configuración guardada. Frontend: " + result.configPath + (result.backupPath ? " · Respaldo creado." : ""));
  } catch (error) {
    message(error.message || String(error), true);
  } finally { refreshButton(); }
});
function refreshButton() {
  $("continue").disabled = !(values.root && values.games && (mode !== "manual" || (values.exe && values.ini)));
}
refresh();
