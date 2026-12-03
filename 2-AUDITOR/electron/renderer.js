const $ = id => document.getElementById(id);
let mode = "automatic";
const values = { root: "", games: "", exe: "", ini: "" };
const message = (text, error = false) => { $("message").textContent = text; $("message").classList.toggle("error", error); };

function selections() {
  return ["frontend", "emulator", "container"].filter(id => $(id).checked);
}
function isReady() {
  return !!values.root && !!values.games &&
    (mode !== "manual" || (!!values.exe && !!values.ini && selections().length > 0));
}
function refresh() {
  $("form-title").textContent = mode === "automatic" ? "Instalación automática" : "Instalación manual";
  $("manual-fields").classList.toggle("hidden", mode !== "manual");
  $("continue").disabled = !isReady();
  message(isReady() ? "Rutas seleccionadas. Puedes guardar la configuración." : "Completa las rutas requeridas para continuar.");
}
document.querySelectorAll(".mode-card").forEach(card => card.addEventListener("click", () => {
  mode = card.dataset.mode;
  document.querySelectorAll(".mode-card").forEach(item => item.classList.toggle("selected", item === card));
  refresh();
}));
document.querySelectorAll("[data-pick]").forEach(button => button.addEventListener("click", async () => {
  const kind = button.dataset.pick;
  try {
    const picked = kind === "exe" || kind === "ini"
      ? await window.auditor.pickFile(kind)
      : await window.auditor.pickFolder(kind === "root" ? "Carpeta raíz de Bento" : "Biblioteca de juegos");
    if (picked) {
      values[kind] = picked;
      $(kind).value = picked;
      refresh();
    }
  } catch (error) { message(error.message, true); }
}));
document.querySelectorAll("#manual-fields input[type=checkbox]").forEach(input => input.addEventListener("change", refresh));
$("continue").addEventListener("click", async () => {
  $("continue").disabled = true;
  message("Guardando las rutas y verificando la configuración…");
  try {
    const result = await window.auditor.saveLibrary({
      mode, root: values.root, games: values.games, exe: values.exe, ini: values.ini,
      selectedComponents: selections()
    });
    message("Configuración guardada. " + result.configPath + " · Registro: " + result.installationPath +
      (result.backupPath || result.installationBackup ? " · Respaldo creado." : ""));
  } catch (error) {
    message(error.message || String(error), true);
  } finally { $("continue").disabled = !isReady(); }
});
refresh();
