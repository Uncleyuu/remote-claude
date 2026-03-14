const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('electronAPI', {
  getConfig: () => ipcRenderer.invoke('get-config'),
  saveConfig: (config) => ipcRenderer.invoke('save-config', config),
  selectDirectory: () => ipcRenderer.invoke('select-directory'),
  onConfigChange: (callback) => ipcRenderer.on('config-changed', callback),
  onStatusChange: (callback) => ipcRenderer.on('status-changed', callback),
  onLog: (callback) => ipcRenderer.on('log', callback),
  sendLog: (log) => ipcRenderer.send('log', log),
  startAgent: () => ipcRenderer.send('start-agent'),
  stopAgent: () => ipcRenderer.send('stop-agent'),
  onDeviceCode: (callback) => ipcRenderer.on('device-code', callback),
});
