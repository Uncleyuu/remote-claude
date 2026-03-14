// Electron IPC bridge for agent
class ElectronBridge {
  constructor() {
    this.isElectron = process.type === 'renderer' || !!process.env.ELECTRON_STARTING;
  }

  log(type, message) {
    if (this.isElectron && window.electronAPI) {
      window.electronAPI.sendLog({ type, message });
    }
    // Also log to console
    console.log(`[${type.toUpperCase()}] ${message}`);
  }

  sendStatus(status) {
    if (this.isElectron && window.electronAPI) {
      window.electronAPI.sendLog({ type: 'info', message: `Status: ${status}` });
    }
  }

  setDeviceCode(code) {
    if (this.isElectron && window.electronAPI) {
      window.electronAPI.sendLog({ type: 'info', message: `Device Code: ${code}` });
      // We'll emit this through a different channel
    }
  }
}

export { ElectronBridge };
