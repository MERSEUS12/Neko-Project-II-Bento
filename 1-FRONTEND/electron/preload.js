// Expone los controles de ventana a la pagina (contextIsolation activo).
const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("pc98win", {
  min: () => ipcRenderer.send("win:min"),
  max: () => ipcRenderer.send("win:max"),
  close: () => ipcRenderer.send("win:close"),
  isMax: () => ipcRenderer.invoke("win:isMax"),
});
