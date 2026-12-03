const { contextBridge, ipcRenderer } = require("electron");
contextBridge.exposeInMainWorld("auditor", {
  pickFolder: title => ipcRenderer.invoke("auditor:pick-folder", title),
  pickFile: kind => ipcRenderer.invoke("auditor:pick-file", kind),
  saveLibrary: payload => ipcRenderer.invoke("auditor:save-library", payload),
  installComponents: payload => ipcRenderer.invoke("auditor:install-components", payload),
  checkUpdates: root => ipcRenderer.invoke("auditor:check-updates", root),
  onInstallProgress: callback => {
    const listener = (_event, progress) => callback(progress);
    ipcRenderer.on("auditor:install-progress", listener);
    return () => ipcRenderer.removeListener("auditor:install-progress", listener);
  }
});
