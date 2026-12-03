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
  message(isReady() ? "Rutas seleccionadas. Puedes iniciar la instalación." : "Completa las rutas requeridas para continuar.");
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
window.auditor.onInstallProgress(progress => {
  if (progress && progress.message) {
    const detail = progress.total ? ` (${progress.current || 0}/${progress.total})` : "";
    message(progress.message + detail);
  }
});

$("continue").addEventListener("click", async () => {
  $("continue").disabled = true;
  message("Validando las rutas y los permisos de instalación…");
  try {
    const selectedComponents = mode === "automatic"
      ? ["frontend", "emulator", "container"]
      : selections();
    const configuration = await window.auditor.saveLibrary({
      mode, root: values.root, games: values.games, exe: values.exe, ini: values.ini,
      selectedComponents
    });
    message("Rutas verificadas. Preparando la instalación de los componentes…");
    const result = await window.auditor.installComponents({
      mode, root: values.root, games: values.games, exe: values.exe, ini: values.ini,
      selectedComponents
    });
    const installed = (result.components || []).map(item => item.component + " " + item.version).join(" · ");
    message("Instalación completada: " + installed +
      (result.frontend_config ? " · Biblioteca configurada." : "") +
      (result.installation_backup || (result.frontend_config && result.frontend_config.backup) ? " · Respaldo de configuración creado." : "") +
      ((result.warnings || []).length ? " Aviso: " + result.warnings.join(" ") : ""));
  } catch (error) {
    message(error.message || String(error), true);
  } finally { $("continue").disabled = !isReady(); }
});
refresh();


const updateButton = $("check-updates");
const updateResults = $("update-results");
updateButton.addEventListener("click", async () => {
  updateButton.disabled = true;
  updateResults.classList.remove("error");
  updateResults.textContent = "Consultando Releases estables de Bento…";
  try {
    if (!values.root) throw new Error("Selecciona primero la carpeta raíz de Bento.");
    const report = await window.auditor.checkUpdates(values.root);
    const labels = {
      frontend: "Frontend",
      emulator: "Emulador Neko Project II",
      container: "GamingOverlayHost"
    };
    const available = (report.components || []).filter(item => item.status === "update_available");
    const lines = (report.components || []).map(item => {
      const name = labels[item.component] || item.component;
      if (item.status === "not_installed") return name + ": no instalado.";
      if (item.status === "no_stable_release") return name + ": no hay Release estable utilizable.";
      if (item.status === "up_to_date") return name + ": actualizado (" + item.latest_version + ").";
      if (item.status === "installed_newer") return name + ": la versión instalada (" + item.installed_version + ") es posterior al Release estable disponible (" + item.latest_version + ").";
      return name + ": actualización disponible " + (item.installed_version || "(versión no registrada)") + " → " + item.latest_version + ".";
    });
    updateResults.textContent = lines.join("\n");
    if (!available.length) {
      if (!lines.length) updateResults.textContent = "No se encontraron componentes instalados para actualizar.";
      return;
    }
    if (!values.games) {
      updateResults.textContent += "\nSelecciona también tu biblioteca de juegos para poder instalar las actualizaciones.";
      return;
    }
    const names = available.map(item => labels[item.component] || item.component).join(", ");
    const answer = window.confirm("Hay actualizaciones estables para: " + names +
      ".\n\nEl Auditor descargará y verificará los paquetes, hará copias de seguridad y conservará la biblioteca de juegos. ¿Actualizar ahora?");
    if (!answer) return;
    updateResults.textContent += "\nDescargando, verificando y actualizando…";
    const result = await window.auditor.installComponents({
      mode: "manual",
      root: values.root,
      games: values.games,
      selectedComponents: available.map(item => item.component)
    });
    const installed = (result.components || []).map(item => item.component + " " + item.version).join(" · ");
    updateResults.textContent += "\nActualización completada: " + installed +
      (result.installation_backup ? "\nRespaldo de installation.json creado." : "");
  } catch (error) {
    updateResults.classList.add("error");
    updateResults.textContent += "\n" + (error.message || String(error));
  } finally {
    updateButton.disabled = false;
  }
});
