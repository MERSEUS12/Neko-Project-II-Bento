const { contextBridge, ipcRenderer } = require("electron");
contextBridge.exposeInMainWorld("auditor", {
  pickFolder: title => ipcRenderer.invoke("auditor:pick-folder", title),
  pickFile: kind => ipcRenderer.invoke("auditor:pick-file", kind),
  saveLibrary: payload => ipcRenderer.invoke("auditor:save-library", payload)
});
