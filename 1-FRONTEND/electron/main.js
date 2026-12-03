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
  if (!fs.existsSync(BAT)) throw new Error("No se encuentra:\\n" + BAT);
  const py = findPython();
  if (!py) {
    throw new Error(
      "No se encontro Python 3.\\n\\n" +
      "1. Instala Python desde https://www.python.org/downloads/\\n" +
      "2. Marca \\"Add python.exe to PATH\\" durante la instalacion."
    );
  }

  // El backend es quien reserva el socket. Así no existe una carrera entre
  // comprobar un puerto libre y arrancar Python; además comunica el puerto real.
  const requestedPort = Number(process.env.PC98_PORT || 8098);
  let output = "";
  let startupError = "";
  let effectivePort = null;
  let processExited = false;
  child = spawn(py, ["-u", "-x", BAT], {
    cwd: FRONTEND_DIR,
    env: Object.assign({}, process.env, {
      PC98_NO_BROWSER: "1",
      PC98_PORT: String(requestedPort),
      PC98_DATA_DIR: app.getPath("userData"),
    }),
    windowsHide: true,
    stdio: ["ignore", "pipe", "pipe"],
  });
  child.stdout.on("data", chunk => {
    output += chunk.toString("utf8");
    const match = output.match(/PC98_PORT_READY=(\\d+)/);
    if (match) effectivePort = Number(match[1]);
    if (output.length > 12000) output = output.slice(-6000);
  });
  child.stderr.on("data", chunk => {
    startupError += chunk.toString("utf8");
    if (startupError.length > 12000) startupError = startupError.slice(-6000);
  });
  child.on("error", error => { startupError += error.message; processExited = true; });
  child.on("exit", code => { processExited = true; if (code) startupError += "\\nEl backend terminó con código " + code; });

  for (let i = 0; i < 150; i++) {
    if (effectivePort !== null) {
      PORT = effectivePort;
      URL_BASE = "http://127.0.0.1:" + PORT;
      if (await portOpen(PORT)) return;
    }
    if (processExited) break;
    await sleep(200);
  }
  const detail = startupError.trim() || output.trim();
  throw new Error(
    "El backend no pudo iniciar. Se intentó reservar el puerto " + requestedPort +
    " y el backend no confirmó un puerto activo." +
    (detail ? "\\n\\nDiagnóstico:\\n" + detail : "")
  );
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
