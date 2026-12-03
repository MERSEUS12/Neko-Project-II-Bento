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
  const packagedFrontend = path.join(root, "1-FRONTEND", "resources", "frontend");
  const sourceFrontend = path.join(root, "1-FRONTEND", "frontend");
  const legacyFrontend = path.join(root, "1-FRONTED");
  const configPath = fs.existsSync(path.join(packagedFrontend, "iniciar_pc98.bat")) || fs.existsSync(packagedFrontend)
    ? path.join(packagedFrontend, "config.json")
    : fs.existsSync(sourceFrontend)
      ? path.join(sourceFrontend, "config.json")
      : fs.existsSync(legacyFrontend)
        ? path.join(legacyFrontend, "config.json")
        : path.join(packagedFrontend, "config.json");
  let config = {};
  if (fs.existsSync(configPath)) {
    if (!fs.statSync(configPath).isFile()) throw new Error("La configuración del Frontend no es un archivo.");
    try { config = JSON.parse(fs.readFileSync(configPath, "utf8").replace(/^\\uFEFF/, "")); }
    catch (_) { throw new Error("El config.json existente no es válido; no se modificó."); }
    if (!config || Array.isArray(config) || typeof config !== "object") throw new Error("config.json debe contener un objeto JSON.");
  }
  config.carpeta_juegos = games;
  let exePath = null;
  let iniPath = null;
  if (payload.mode === "manual") {
    exePath = path.resolve(String(payload.exe || ""));
    iniPath = path.resolve(String(payload.ini || ""));
    if (!fs.existsSync(exePath) || !fs.statSync(exePath).isFile() || path.extname(exePath).toLowerCase() !== ".exe") throw new Error("El EXE seleccionado no es válido.");
    if (!fs.existsSync(iniPath) || !fs.statSync(iniPath).isFile() || path.extname(iniPath).toLowerCase() !== ".ini") throw new Error("El INI seleccionado no es válido.");
    config.emulador = exePath;
  }
  fs.mkdirSync(path.dirname(configPath), { recursive: true });
  let backupPath = null;
  if (fs.existsSync(configPath)) {
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    backupPath = configPath + ".bak-" + stamp;
    fs.copyFileSync(configPath, backupPath);
  }
  const tempPath = configPath + ".tmp";
  try {
    fs.writeFileSync(tempPath, JSON.stringify(config, null, 2) + "\n", "utf8");
    fs.renameSync(tempPath, configPath);
  } catch (error) {
    try { fs.rmSync(tempPath, { force: true }); } catch (_) {}
    throw new Error("No se pudo guardar config.json: " + error.message);
  }

  const installationPath = path.join(root, "installation.json");
  let installation = {};
  if (fs.existsSync(installationPath)) {
    try { installation = JSON.parse(fs.readFileSync(installationPath, "utf8").replace(/^\\uFEFF/, "")); }
    catch (_) { throw new Error("installation.json existente no es válido; no se modificó."); }
    if (!installation || Array.isArray(installation) || typeof installation !== "object") throw new Error("installation.json debe contener un objeto JSON.");
  }
  const frontendEntry = [
    path.join(root, "1-FRONTEND", "resources", "frontend", "iniciar_pc98.bat"),
    path.join(root, "1-FRONTEND", "frontend", "iniciar_pc98.bat"),
    path.join(root, "1-FRONTED", "iniciar_pc98.bat")
  ].find(p => fs.existsSync(p)) || path.join(root, "1-FRONTEND", "resources", "frontend", "iniciar_pc98.bat");
  const selected = Array.isArray(payload.selectedComponents)
    ? payload.selectedComponents.filter(id => ["frontend", "emulator", "container"].includes(id)) : [];
  installation.schema_version = 1;
  installation.root = root;
  installation.games_path = games;
  if (exePath) installation.emulator_executable = exePath;
  installation.frontend_entry = frontendEntry;
  installation.layout = fs.existsSync(path.join(root, "1-FRONTED")) && !fs.existsSync(path.join(root, "1-FRONTEND")) ? "legacy" : "bento";
  installation.preferences = Object.assign({}, installation.preferences || {}, {
    setup_mode: payload.mode,
    emulator_ini: iniPath,
    selected_components: selected
  });
  installation.created_at = installation.created_at || new Date().toISOString();
  installation.updated_at = new Date().toISOString();
  let installationBackup = null;
  if (fs.existsSync(installationPath)) {
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    installationBackup = installationPath + ".bak-" + stamp;
    fs.copyFileSync(installationPath, installationBackup);
  }
  const installationTemp = installationPath + ".tmp";
  try {
    fs.writeFileSync(installationTemp, JSON.stringify(installation, null, 2) + "\n", "utf8");
    fs.renameSync(installationTemp, installationPath);
  } catch (error) {
    try { fs.rmSync(installationTemp, { force: true }); } catch (_) {}
    throw new Error("No se pudo guardar installation.json: " + error.message);
  }
  return { configPath, gamesPath: games, backupPath, installationPath, installationBackup, selectedComponents: selected };
});
