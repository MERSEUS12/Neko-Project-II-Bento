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
  const candidates = [
    path.join(root, "1-FRONTEND", "frontend", "config.json"),
    path.join(root, "1-FRONTED", "config.json")
  ];
  const configPath = candidates.find(p => fs.existsSync(path.dirname(p))) || candidates[0];
  let config = {};
  if (fs.existsSync(configPath)) {
    if (!fs.statSync(configPath).isFile()) throw new Error("La configuración del Frontend no es un archivo.");
    try { config = JSON.parse(fs.readFileSync(configPath, "utf8").replace(/^\\uFEFF/, "")); }
    catch (_) { throw new Error("El config.json existente no es válido; no se modificó."); }
    if (!config || Array.isArray(config) || typeof config !== "object") throw new Error("config.json debe contener un objeto JSON.");
  }
  config.carpeta_juegos = games;
  if (payload.mode === "manual" && payload.exe) {
    const exe = path.resolve(payload.exe);
    if (!fs.existsSync(exe) || !fs.statSync(exe).isFile() || path.extname(exe).toLowerCase() !== ".exe") throw new Error("El EXE seleccionado no es válido.");
    config.emulador = exe;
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
  return { configPath, gamesPath: games, backupPath };
});
