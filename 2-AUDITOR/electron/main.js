const { app, BrowserWindow, dialog, ipcMain, Menu } = require("electron");
const fs = require("fs");
const path = require("path");

let win;

function createWindow() {
  win = new BrowserWindow({
    width: 1120, height: 760, minWidth: 920, minHeight: 640,
    backgroundColor: "#090d0b", autoHideMenuBar: true,
    title: "NEKO PROJECT II BENTO — Auditor",
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true, nodeIntegration: false, sandbox: true
    }
  });
  win.loadFile(path.join(__dirname, "index.html"));
}

app.whenReady().then(() => { Menu.setApplicationMenu(null); createWindow(); });
app.on("window-all-closed", () => { if (process.platform !== "darwin") app.quit(); });

ipcMain.handle("auditor:pick-folder", async (_event, title) => {
  const result = await dialog.showOpenDialog(win, { title, properties: ["openDirectory", "createDirectory"] });
  return result.canceled ? null : result.filePaths[0];
});
ipcMain.handle("auditor:pick-file", async (_event, kind) => {
  const filters = kind === "exe"
    ? [{ name: "Ejecutable de Windows", extensions: ["exe"] }]
    : [{ name: "Configuración del emulador", extensions: ["ini"] }];
  const result = await dialog.showOpenDialog(win, { properties: ["openFile"], filters });
  return result.canceled ? null : result.filePaths[0];
});

ipcMain.handle("auditor:save-library", async (_event, payload) => {
  if (!payload || !["automatic", "manual"].includes(payload.mode)) throw new Error("Modo de instalación no válido.");
  const root = path.resolve(String(payload.root || ""));
  const games = path.resolve(String(payload.games || ""));
  if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) throw new Error("La carpeta raíz no existe.");
  if (!fs.existsSync(games) || !fs.statSync(games).isDirectory()) throw new Error("La biblioteca de juegos no existe.");

  // Comprueba permisos antes de tocar config.json o installation.json.
  // Evita dejar una configuración parcialmente guardada en carpetas protegidas.
  const permissionProbe = path.join(root, ".bento-write-test-" + process.pid + "-" + Date.now());
  let probeFd = null;
  try {
    probeFd = fs.openSync(permissionProbe, "wx");
    fs.closeSync(probeFd);
    probeFd = null;
    fs.unlinkSync(permissionProbe);
  } catch (error) {
    if (probeFd !== null) {
      try { fs.closeSync(probeFd); } catch (_) {}
    }
    try { fs.rmSync(permissionProbe, { force: true }); } catch (_) {}
    if (error && ["EACCES", "EPERM", "EROFS"].includes(error.code)) {
      throw new Error(
        "Windows no permite escribir en la carpeta raíz seleccionada. " +
        "Elige una carpeta donde tu usuario tenga permisos de escritura o vuelve a abrir el Auditor con «Ejecutar como administrador». " +
        "No se modificó la configuración."
      );
    }
    throw new Error("No se pudo comprobar la escritura en la carpeta raíz: " + (error.message || error));
  }

  let exePath = null;
  let iniPath = null;
  if (payload.mode === "manual") {
    exePath = path.resolve(String(payload.exe || ""));
    iniPath = path.resolve(String(payload.ini || ""));
    if (!fs.existsSync(exePath) || !fs.statSync(exePath).isFile() || path.extname(exePath).toLowerCase() !== ".exe") throw new Error("El EXE seleccionado no es válido.");
    if (!fs.existsSync(iniPath) || !fs.statSync(iniPath).isFile() || path.extname(iniPath).toLowerCase() !== ".ini") throw new Error("El INI seleccionado no es válido.");
  }

  // El Frontend puede no estar instalado todavía: nunca crear su carpeta para guardar las rutas.
  const frontendCandidates = [
    path.join(root, "1-FRONTEND", "resources", "frontend"),
    path.join(root, "1-FRONTEND", "frontend"),
    path.join(root, "1-FRONTED")
  ];
  const frontendDir = frontendCandidates.find(dir =>
    fs.existsSync(path.join(dir, "iniciar_pc98.bat")) || fs.existsSync(path.join(dir, "config.json"))
  ) || null;
  const configPath = frontendDir ? path.join(frontendDir, "config.json") : null;
  let backupPath = null;
  if (configPath && fs.existsSync(configPath)) {
    if (!fs.statSync(configPath).isFile()) throw new Error("La configuración del Frontend no es un archivo.");
    let config;
    try { config = JSON.parse(fs.readFileSync(configPath, "utf8").replace(/^\uFEFF/, "")); }
    catch (_) { throw new Error("El config.json existente no es válido; no se modificó."); }
    if (!config || Array.isArray(config) || typeof config !== "object") throw new Error("config.json debe contener un objeto JSON.");
    config.carpeta_juegos = games;
    if (exePath) config.emulador = exePath;
    backupPath = configPath + ".bak-" + new Date().toISOString().replace(/[:.]/g, "-");
    fs.copyFileSync(configPath, backupPath);
    const tempPath = configPath + ".tmp";
    try {
      fs.writeFileSync(tempPath, JSON.stringify(config, null, 2) + "\n", "utf8");
      fs.renameSync(tempPath, configPath);
    } catch (error) {
      try { fs.rmSync(tempPath, { force: true }); } catch (_) {}
      throw new Error("No se pudo actualizar config.json del Frontend: " + error.message);
    }
  }

  const installationPath = path.join(root, "installation.json");
  let installation = {};
  if (fs.existsSync(installationPath)) {
    try { installation = JSON.parse(fs.readFileSync(installationPath, "utf8").replace(/^\uFEFF/, "")); }
    catch (_) { throw new Error("installation.json existente no es válido; no se modificó."); }
    if (!installation || Array.isArray(installation) || typeof installation !== "object") throw new Error("installation.json debe contener un objeto JSON.");
  }
  const selected = Array.isArray(payload.selectedComponents)
    ? payload.selectedComponents.filter(id => ["frontend", "emulator", "container"].includes(id)) : [];
  let installationBackup = null;
  if (fs.existsSync(installationPath)) {
    installationBackup = installationPath + ".bak-" + new Date().toISOString().replace(/[:.]/g, "-");
    fs.copyFileSync(installationPath, installationBackup);
  }
  installation.schema_version = 1;
  installation.root = root;
  installation.games_path = games;
  if (exePath) installation.emulator_executable = exePath;
  if (iniPath) installation.emulator_ini = iniPath;
  installation.frontend_entry = frontendDir ? path.join(frontendDir, "iniciar_pc98.bat") : null;
  installation.layout = frontendDir && frontendDir.includes("1-FRONTED") ? "legacy" : "bento";
  installation.preferences = Object.assign({}, installation.preferences || {}, {
    setup_mode: payload.mode, selected_components: selected
  });
  installation.created_at = installation.created_at || new Date().toISOString();
  installation.updated_at = new Date().toISOString();
  const installationTemp = installationPath + ".tmp";
  try {
    fs.writeFileSync(installationTemp, JSON.stringify(installation, null, 2) + "\n", "utf8");
    fs.renameSync(installationTemp, installationPath);
  } catch (error) {
    try { fs.rmSync(installationTemp, { force: true }); } catch (_) {}
    throw new Error("No se pudo guardar installation.json en la carpeta raíz: " + error.message);
  }
  return { configPath, gamesPath: games, backupPath, installationPath, installationBackup, selectedComponents: selected,
    frontendConfigured: !!(configPath && fs.existsSync(configPath)) };
});
