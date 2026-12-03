const { app, BrowserWindow, dialog, ipcMain, Menu } = require("electron");
const fs = require("fs");
const path = require("path");
const os = require("os");
const { spawn } = require("child_process");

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
  if (!payload || !["automatic", "manual"].includes(payload.mode)) {
    throw new Error("Modo de instalación no válido.");
  }
  const root = path.resolve(String(payload.root || ""));
  const games = path.resolve(String(payload.games || ""));
  if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) {
    throw new Error("La carpeta raíz no existe.");
  }
  if (!fs.existsSync(games) || !fs.statSync(games).isDirectory()) {
    throw new Error("La biblioteca de juegos no existe.");
  }

  // Preflight de escritura sin guardar configuración antes de que termine la instalación.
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

  let exe = null;
  let ini = null;
  if (payload.mode === "manual") {
    exe = path.resolve(String(payload.exe || ""));
    ini = path.resolve(String(payload.ini || ""));
    if (!fs.existsSync(exe) || !fs.statSync(exe).isFile() || path.extname(exe).toLowerCase() !== ".exe") {
      throw new Error("El EXE seleccionado no es válido.");
    }
    if (!fs.existsSync(ini) || !fs.statSync(ini).isFile() || path.extname(ini).toLowerCase() !== ".ini") {
      throw new Error("El INI seleccionado no es válido.");
    }
  }
  return { validated: true, root, gamesPath: games, exe, ini };
});

ipcMain.handle("auditor:install-components", async (_event, payload) => {
  if (!payload || !["automatic", "manual"].includes(payload.mode)) {
    throw new Error("Modo de instalación no válido.");
  }
  const root = path.resolve(String(payload.root || ""));
  const games = path.resolve(String(payload.games || ""));
  if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) throw new Error("La carpeta raíz no existe.");
  if (!fs.existsSync(games) || !fs.statSync(games).isDirectory()) throw new Error("La biblioteca de juegos no existe.");

  const allowed = ["frontend", "emulator", "container"];
  const components = payload.mode === "automatic"
    ? allowed
    : Array.isArray(payload.selectedComponents)
      ? [...new Set(payload.selectedComponents)]
      : [];
  if (!components.length || components.some(id => !allowed.includes(id))) {
    throw new Error("Selecciona al menos un componente válido.");
  }

  const destinations = {
    frontend: path.join(root, "1-FRONTEND"),
    emulator: path.join(root, "3-EMULATOR"),
    container: path.join(root, "4-OVERLAY")
  };
  const conflicts = components.filter(id => fs.existsSync(destinations[id]));
  let overwriteComponents = [];
  if (conflicts.length) {
    const names = conflicts.map(id => ({
      frontend: "Frontend",
      emulator: "Emulador Neko Project II",
      container: "GamingOverlayHost"
    })[id]);
    const answer = await dialog.showMessageBox(win, {
      type: "warning",
      title: "Actualizar componentes existentes",
      message: "Ya existen componentes en la carpeta seleccionada.",
      detail: names.join("\n") + "\n\nEl Auditor conservará una copia de seguridad antes de sustituirlos. ¿Continuar?",
      buttons: ["Cancelar", "Respaldar y actualizar"],
      defaultId: 0,
      cancelId: 0,
      noLink: true
    });
    if (answer.response !== 1) throw new Error("Actualización cancelada. No se sustituyó ningún componente.");
    overwriteComponents = conflicts;
  }

  const coreExe = app.isPackaged
    ? path.join(process.resourcesPath, "Auditor.exe")
    : path.join(__dirname, "..", "dist", "Auditor.exe");
  if (!fs.existsSync(coreExe)) {
    throw new Error("No se encontró el motor Auditor.exe. Vuelve a compilar el paquete completo del Auditor.");
  }

  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "bento-auditor-"));
  const requestPath = path.join(tempDir, "install-request.json");
  const request = {
    root, games, components, overwrite_components: overwriteComponents,
    exe: payload.exe || null, ini: payload.ini || null
  };
  fs.writeFileSync(requestPath, JSON.stringify(request), "utf8");

  try {
    const result = await new Promise((resolve, reject) => {
      const child = spawn(coreExe, ["--install-request", requestPath], {
        windowsHide: true,
        cwd: root,
        stdio: ["ignore", "pipe", "pipe"]
      });
      let stdout = "";
      let stderr = "";
      let finalResult = null;
      const consume = chunk => {
        stdout += chunk.toString("utf8");
        const lines = stdout.split(/\r?\n/);
        stdout = lines.pop() || "";
        for (const line of lines) {
          if (!line.trim()) continue;
          try {
            const item = JSON.parse(line);
            if (item.type === "progress") win.webContents.send("auditor:install-progress", item);
            if (item.type === "result") finalResult = item;
          } catch (_) {
            // Las líneas informativas no estructuradas no se interpretan como comandos.
          }
        }
      };
      child.stdout.on("data", consume);
      child.stderr.on("data", chunk => { stderr += chunk.toString("utf8"); });
      child.on("error", reject);
      child.on("close", code => {
        if (stdout.trim()) {
          try {
            const item = JSON.parse(stdout);
            if (item.type === "result") finalResult = item;
            if (item.type === "progress") win.webContents.send("auditor:install-progress", item);
          } catch (_) {}
        }
        if (code === 0 && finalResult && finalResult.ok) resolve(finalResult);
        else reject(new Error(
          finalResult && finalResult.error
            ? finalResult.error
            : (stderr.trim() || "El motor de instalación terminó sin confirmar el resultado.")
        ));
      });
    });
    return result;
  } finally {
    try { fs.rmSync(tempDir, { recursive: true, force: true }); } catch (_) {}
  }
});



ipcMain.handle("auditor:check-updates", async (_event, rootValue) => {
  const root = path.resolve(String(rootValue || ""));
  if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) {
    throw new Error("Selecciona una carpeta raíz válida antes de buscar actualizaciones.");
  }
  const coreExe = app.isPackaged
    ? path.join(process.resourcesPath, "Auditor.exe")
    : path.join(__dirname, "..", "dist", "Auditor.exe");
  if (!fs.existsSync(coreExe)) throw new Error("No se encontró Auditor.exe.");
  return await new Promise((resolve, reject) => {
    const child = spawn(coreExe, ["--check-updates", root], {
      windowsHide: true, cwd: root, stdio: ["ignore", "pipe", "pipe"]
    });
    let stdout = "", stderr = "";
    child.stdout.on("data", chunk => { stdout += chunk.toString("utf8"); });
    child.stderr.on("data", chunk => { stderr += chunk.toString("utf8"); });
    child.on("error", reject);
    child.on("close", code => {
      let result;
      try { result = JSON.parse(stdout.trim()); }
      catch (_) { return reject(new Error(stderr.trim() || "La consulta de versiones devolvió una respuesta inválida.")); }
      if (code === 0 && result.ok) resolve(result);
      else reject(new Error(result.error || stderr.trim() || "No se pudieron consultar las actualizaciones."));
    });
  });
});
