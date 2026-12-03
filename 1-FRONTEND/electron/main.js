// Frontend NEC PC-98 en Electron: arranca el mismo backend del .bat y muestra la interfaz.
const { app, BrowserWindow, dialog, Menu, ipcMain } = require("electron");
const { spawn, spawnSync } = require("child_process");
const path = require("path");
const fs = require("fs");
const http = require("http");
const net = require("net");

let FRONTEND_DIR = null;
let BAT = null;
let PORT = Number(process.env.PC98_PORT || 8098);
let URL_BASE = "http://127.0.0.1:" + PORT;

let child = null;      // proceso del backend si lo arrancamos nosotros
let win = null;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Si resources/ no es escribible (p. ej. Program Files), copiamos el frontend a userData.
function resolveFrontendDir() {
  if (!app.isPackaged) return path.resolve(__dirname, "..", "frontend");
  const src = path.join(process.resourcesPath, "frontend");
  try {
    const probe = path.join(src, ".wtest");
    fs.writeFileSync(probe, "1");
    fs.unlinkSync(probe);
    return src;
  } catch (e) {
    const dst = path.join(app.getPath("userData"), "frontend");
    try {
      fs.mkdirSync(dst, { recursive: true });
      // Refresca el código instalado en cada inicio; los datos del usuario
      // viven en userData, fuera de esta copia de archivos de programa.
      fs.cpSync(src, dst, { recursive: true, force: true });
      return dst;
    } catch (e2) {
      return src;   // ultimo recurso
    }
  }
}

function portOpen(port = PORT) {
  return new Promise((resolve) => {
    const req = http.get("http://127.0.0.1:" + port, (res) => { res.resume(); resolve(true); });
    req.on("error", () => resolve(false));
    req.setTimeout(700, () => { req.destroy(); resolve(false); });
  });
}

function canBindPort(port) {
  return new Promise((resolve) => {
    const server = net.createServer();
    server.once("error", () => resolve(false));
    server.listen({ host: "127.0.0.1", port, exclusive: true }, () => {
      server.close(() => resolve(true));
    });
  });
}

async function findAvailablePort(preferred) {
  for (let port = preferred; port <= preferred + 30; port++) {
    if (await canBindPort(port)) return port;
  }
  return new Promise((resolve, reject) => {
    const server = net.createServer();
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const port = server.address().port;
      server.close(() => resolve(port));
    });
  });
}

function findPython() {
  const cands = [];
  const where = spawnSync("where", ["python"], { encoding: "utf8" });
  if (where.status === 0) {
    where.stdout.split(/\r?\n/).map((s) => s.trim()).filter(Boolean).forEach((p) => cands.push(p));
  }
  [
    path.join(process.env.LOCALAPPDATA || "", "Programs", "Python"),
    "C:\\Python3*",
    process.env.ProgramFiles || "C:\\Program Files",
  ].forEach((base) => {
    if (!base) return;
    try {
      fs.readdirSync(base).forEach((d) => {
        const exe = path.join(base, d, "python.exe");
        if (fs.existsSync(exe)) cands.push(exe);
      });
    } catch (e) { /* carpeta inexistente */ }
  });
  for (const c of cands) {
    if (!c || /WindowsApps/i.test(c)) continue;
    const t = spawnSync(c, ["-c", "import sys"], { stdio: "ignore" });
    if (t.status === 0) return c;
  }
  return null;
}

async function ensureBackend() {
  if (await portOpen(PORT)) return;          // ya hay servidor en el puerto preferido
  PORT = await findAvailablePort(PORT);
  URL_BASE = "http://127.0.0.1:" + PORT;
  if (!fs.existsSync(BAT)) throw new Error("No se encuentra:\n" + BAT);
  const py = findPython();
  if (!py) {
    throw new Error(
      "No se encontro Python 3.\n\n" +
      "1. Instala Python desde https://www/python.org/downloads/\n" +
      "2. Marca \"Add python.exe to PATH\" durante la instalacion."
    );
  }
  // Mismo codigo que el .bat, sin ventana de consola y sin abrir el navegador.
  child = spawn(py, ["-x", BAT], {
    cwd: FRONTEND_DIR,
    env: Object.assign({}, process.env, {
      PC98_NO_BROWSER: "1",
      PC98_PORT: String(PORT),
      PC98_DATA_DIR: app.getPath("userData"),
    }),
    windowsHide: true,
    stdio: "ignore",
  });
  child.on("error", () => { child = null; });
  for (let i = 0; i < 100; i++) {           // espera maxima ~20 s
    if (await portOpen()) return;
    await sleep(200);
  }
  throw new Error("El backend no arranco en " + URL_BASE);
}

function createWindow() {
  win = new BrowserWindow({
    width: 1280,
    height: 820,
    minWidth: 940,
    minHeight: 600,
    frame: false,                 // sin barra de titulo nativa (la da la app)
    backgroundColor: "#0a0d10",
    autoHideMenuBar: true,
    title: "NEC PC-98 Emulador",
    icon: app.isPackaged
      ? path.join(process.resourcesPath, "icono.ico")
      : path.join(__dirname, "icono.ico"),
    show: false,
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false,
      spellcheck: false,
    },
  });
  win.once("ready-to-show", () => win.show());
  win.webContents.setWindowOpenHandler(({ url }) => {
    require("electron").shell.openExternal(url);   // los enlaces salen al navegador
    return { action: "deny" };
  });
  win.loadURL(URL_BASE);
}

app.whenReady().then(async () => {
  try {
    Menu.setApplicationMenu(null);        // sin barra File/Edit/View/Window
    FRONTEND_DIR = resolveFrontendDir();
    BAT = path.join(FRONTEND_DIR, "iniciar_pc98.bat");
    await ensureBackend();
    createWindow();
  } catch (e) {
    dialog.showErrorBox("NEC PC-98 Emulador", String(e.message || e));
    app.quit();
  }
});

app.on("window-all-closed", () => {
  app.quit();                                     // en Windows se cierra todo
});

// Controles de la barra de titulo de la app (frame: false).
ipcMain.on("win:min", () => win && win.minimize());
ipcMain.on("win:max", () => {
  if (!win) return;
  win.isMaximized() ? win.unmaximize() : win.maximize();
});
ipcMain.on("win:close", () => win && win.close());
ipcMain.handle("win:isMax", () => (win ? win.isMaximized() : false));

app.on("before-quit", () => {
  if (child && !child.killed) {
    // Matar todo el arbol: python puede haberse re-creado bajo otro hijo.
    try {
      spawnSync("taskkill", ["/pid", String(child.pid), "/T", "/F"], { stdio: "ignore" });
    } catch (e) {
      try { child.kill(); } catch (e2) { /* ya termino */ }
    }
    child = null;
  }
});
