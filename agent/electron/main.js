import { app, BrowserWindow, ipcMain, dialog, Menu, Tray, nativeImage } from 'electron';
import path from 'path';
import { fileURLToPath } from 'url';
import url from 'url';
import { spawn } from 'child_process';
import { writeFile, readFile } from 'fs/promises';
import { Buffer } from 'buffer';
import os from 'os';
import fsExtra from 'fs-extra';
import fs from 'fs';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

let mainWindow = null;
let agentProcess = null;
let agentInstance = null;  // For packaged mode
let tray = null;

// Crash logging - use fixed path for reliability
const CRASH_LOG = 'C:\\agent-crash.log';
const DEBUG_LOG = 'C:\\agent-debug.log';

function logCrash(tag, err) {
  try {
    const timestamp = new Date().toISOString();
    const text =
      `[${timestamp}] ${tag}\n` +
      (err instanceof Error ? `${err.stack || err.message}\n` : `${String(err)}\n`) +
      '---\n';
    fs.appendFileSync(CRASH_LOG, text);
  } catch (e) {
    // Nothing we can do
  }
}

function writeDebugLog(message) {
  try {
    const timestamp = new Date().toISOString();
    const text = `[${timestamp}] ${message}\n`;
    fs.appendFileSync(DEBUG_LOG, text);
  } catch (e) {
    // Nothing we can do
  }
}

process.on('uncaughtException', (err) => {
  console.error('[uncaughtException]', err);
  logCrash('uncaughtException', err);
});

process.on('unhandledRejection', (err) => {
  console.error('[unhandledRejection]', err);
  logCrash('unhandledRejection', err);
});

// Lazy load SDK - only import when actually needed
let sdkLoaded = false;
async function loadClaudeSdk() {
  if (sdkLoaded) return true;

  try {
    sendLog('info', 'Loading Claude SDK...');
    logCrash('SDK_LOAD_START', 'Starting import');

    await import('@anthropic-ai/claude-agent-sdk');

    logCrash('SDK_LOAD_SUCCESS', 'Import successful');
    sdkLoaded = true;
    sendLog('info', 'Claude SDK loaded');
    return true;
  } catch (err) {
    logCrash('SDK_IMPORT', err);
    sendLog('error', `SDK load failed: ${err.message}`);
    console.error('[SDK import failed]', err);
    return false;
  }
}

async function startAgent() {
  if (agentProcess || agentInstance) {
    sendLog('warning', 'Agent is already running');
    return;
  }

  if (app.isPackaged) {
    // Import and start agent manually
    try {
      const win = mainWindow;
      const log = (msg) => {
        if (win && win.webContents) {
          win.webContents.send('log', { type: 'info', message: msg });
        }
      };

      // Set manual start mode before importing
      process.env.ELECTRON_MANUAL_START = '1';

      log('Importing agent module...');
      const agentPath = path.join(__dirname, '../src/index.js');
      const agentModule = await import(url.pathToFileURL(agentPath).href);

      log('Agent module imported, starting...');

      // Get the exported class
      const { RemoteClaudeAgent } = agentModule;

      // Use correct config path for packaged app
      const userDataPath = app.getPath('userData');
      const configPath = path.join(userDataPath, 'config.json');

      log(`Config path: ${configPath}`);

      // Ensure config exists
      if (!fs.existsSync(configPath)) {
        log('Creating config directory...');
        fs.mkdirSync(userDataPath, { recursive: true });

        // Check for default config in app resources
        const defaultConfigPath = path.join(__dirname, '../src/config/config.json');
        if (fs.existsSync(defaultConfigPath)) {
          log('Copying default config...');
          const configData = fs.readFileSync(defaultConfigPath, 'utf-8');
          fs.writeFileSync(configPath, configData);
        } else {
          log('Creating default config...');
          const defaultConfig = {
            serverUrl: 'http://localhost:3000',
            name: 'My Dev Machine',
            rootWorkspacePath: getDefaultRootPath()
          };
          fs.writeFileSync(configPath, JSON.stringify(defaultConfig, null, 2));
        }
      }

      // Read config to show what we're connecting to
      const configData = fs.readFileSync(configPath, 'utf-8');
      const config = JSON.parse(configData);
      log(`Server: ${config.serverUrl}`);
      log(`Device: ${config.name}`);
      if (config.deviceCode) {
        log(`Device Code: ${config.deviceCode}`);
      }

      // Redirect console.log and console.error to UI (keep active for entire session)
      const originalLog = console.log;
      const originalError = console.error;
      console.log = (...args) => {
        originalLog(...args);
        const msg = args.join(' ');
        log(msg);
        writeDebugLog('[LOG] ' + msg);
      };
      console.error = (...args) => {
        originalError(...args);
        const msg = args.join(' ');
        log('ERROR: ' + msg);
        writeDebugLog('[ERROR] ' + msg);
      };

      writeDebugLog('=== Starting Agent ===');
      agentInstance = new RemoteClaudeAgent(configPath);
      writeDebugLog('Agent instance created');
      await agentInstance.start();
      writeDebugLog('Agent start() completed');

      // Don't restore console functions - keep redirecting for the entire session

      log('Agent started!');
    } catch (err) {
      if (mainWindow && mainWindow.webContents) {
        mainWindow.webContents.send('log', { type: 'error', message: `Failed: ${err.message}` });
      }
      console.error(err);
      agentInstance = null;
    }
    return;
  }

  // Dev mode: spawn as child process
  const scriptPath = path.join(__dirname, '../src/index.js');
  agentProcess = spawn('node', [scriptPath], {
    cwd: path.join(__dirname, '..'),
    env: { ...process.env, ELECTRON_MODE: '1' }
  });

  agentProcess.stdout.on('data', (data) => {
    const output = data.toString().trim();
    if (output) {
      sendLog('info', output);
      const plainOutput = output.replace(/\x1b\[[0-9;]*m/g, '');
      const deviceCodeMatch = plainOutput.match(/Device code:?\s*([A-Z0-9-]+)/i);
      if (deviceCodeMatch) {
        sendDeviceCode(deviceCodeMatch[1]);
      }
      if (plainOutput.toLowerCase().includes('connected')) {
        sendStatusChange('online');
      } else if (plainOutput.toLowerCase().includes('disconnected')) {
        sendStatusChange('offline');
      } else if (plainOutput.toLowerCase().includes('ready')) {
        sendStatusChange('ready');
      }
    }
  });

  agentProcess.stderr.on('data', (data) => {
    const output = data.toString().trim();
    if (output) {
      sendLog('error', output);
    }
  });

  agentProcess.on('close', (code) => {
    agentProcess = null;
    sendLog('info', `Agent exited with code ${code || 0}`);
    sendStatusChange('offline');
  });

  agentProcess.on('error', (err) => {
    agentProcess = null;
    sendLog('error', `Failed to start agent: ${err.message}`);
    sendStatusChange('offline');
  });
}

function stopAgent() {
  if (app.isPackaged) {
    // Stop the embedded agent instance
    if (agentInstance) {
      sendLog('info', 'Stopping agent...');
      try {
        agentInstance.stop();  // Use stop() instead of shutdown() to avoid process.exit
        agentInstance = null;
        sendLog('info', 'Agent stopped');
      } catch (err) {
        sendLog('error', `Stop failed: ${err.message}`);
        agentInstance = null;
      }
    } else {
      sendLog('warning', 'Agent is not running');
    }
    return;
  }

  if (!agentProcess) {
    sendLog('warning', 'Agent is not running');
    return;
  }

  sendLog('info', 'Stopping agent...');
  agentProcess.kill('SIGTERM');
  // Force kill after 5 seconds
  setTimeout(() => {
    if (agentProcess) {
      agentProcess.kill('SIGKILL');
    }
  }, 5000);
}

function sendLog(type, message) {
  if (mainWindow && mainWindow.webContents && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('log', { type, message });
  }
}

function sendStatusChange(status) {
  if (mainWindow && mainWindow.webContents && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('status-changed', status);
  }
}

function sendDeviceCode(code) {
  if (mainWindow && mainWindow.webContents && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('device-code', code);
  }
}

function getDefaultRootPath() {
  const platform = process.platform;
  const homeDir = os.homedir();

  switch (platform) {
    case 'win32':
      // Windows: use user's home directory or C:\ as fallback
      return homeDir || 'C:\\';
    case 'darwin':
      // macOS: use /Users/username or /Users
      return homeDir || '/Users';
    case 'linux':
      // Linux: use /home/username or /home
      return homeDir || '/home';
    default:
      return homeDir || '/';
  }
}

function createTray() {
  // Create a simple colored square icon using base64
  const iconData = 'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAABHNCSVQICAgIfAhkiAAAAAlwSFlzAAAAdgAAAHYBTnsmCAAAABl0RVh0U29mdHdhcmUAd3d3Lmlua3NjYXBlLm9yZ5vuPBoAAAHGSURBVDiNpZPLS1RRGMV/773q07npmFVkxIxsTMGwsLGwsJCPYiNMTRq0KjQ0MbumAmJ0dxcXI9iYmOYmNmFmzs6N4fudXd7h3mhOPPfe9fv1A27ZtA5glEbgCQyiAOQUicQCIdSCCWQ3GrKQCoEAtCJBGKIQLUSCaQSEWohEJhENqhkJv+zjvnAGpABUIABUggFqABKIAFSAAlQgCqABKAAVaAAKIAEWgAClCAWoAEogAVID5T3p+AO7SNQulUk1VN9e1Wu2s1+vt0Wq9ZXP5xueV2tr65WVlZXX7XZrB2q12nW5fD5fWqNUKlmHIZfLAQDf+1arNcMwjE6ng1wuZx4+fZp79+5lvV7P7e3tFZrNZrfZbFZXV9vnzZtndXZ2ZkuXLpXX6XScn58fq9VafX19nU2bNhmlUomdO3dmOpvNejQaMTIyMpiZmdF0Oi0Gg5Gjo+Omv7//Wq1W5+zsbLl06ZJ4eXnhnj178qZPn37q9XrfPp/PZ35+/uXh4eFDwPPxOYlEIlcrFeVymU6nk2azWaZSqfSeO3duFf+P4T/iPoAqUBBQgFKgAKFABUgAJUKA6AENWgAEUoAIoAYd0AqlQD1B/wG0hCXb2Y9MWgAAAABJRU5ErkJggg==';
  const trayIcon = nativeImage.createFromBuffer(Buffer.from(iconData, 'base64'));

  tray = new Tray(trayIcon);
  tray.setToolTip('Remote Claude Agent');

  const contextMenu = Menu.buildFromTemplate([
    {
      label: 'Show Window',
      click: () => {
        if (mainWindow) {
          mainWindow.show();
          mainWindow.restore();
          mainWindow.focus();
        }
      }
    },
    {
      label: 'Hide Window',
      click: () => {
        if (mainWindow) {
          mainWindow.hide();
        }
      }
    },
    { type: 'separator' },
    {
      label: 'Quit',
      click: () => {
        app.quit();
      }
    }
  ]);

  tray.setContextMenu(contextMenu);

  // Single click to toggle window visibility
  tray.on('click', () => {
    if (mainWindow) {
      if (mainWindow.isVisible()) {
        mainWindow.hide();
      } else {
        mainWindow.show();
        mainWindow.restore();
        mainWindow.focus();
      }
    }
  });

  // Double click always shows window
  tray.on('double-click', () => {
    if (mainWindow) {
      mainWindow.show();
      mainWindow.restore();
      mainWindow.focus();
    }
  });
}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 900,
    height: 700,
    minWidth: 600,
    minHeight: 500,
    resizable: true,
    frame: true,
    titleBarStyle: 'default',
    backgroundColor: '#FFF8F0',
    menuBarVisible: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
    });

  // 设置空菜单，完全移除默认菜单
  Menu.setApplicationMenu(null);

  mainWindow.loadFile(path.join(__dirname, '../index.html'));

  // Create system tray
  createTray();

  // Don't auto-start agent - let user manually start it
  // This helps debug crash issues
  mainWindow.webContents.on('did-finish-load', () => {
    sendLog('info', 'Ready. Click "Start Agent" button to begin.');
  });

  // DevTools in development
  if (process.argv.includes('--dev')) {
    mainWindow.webContents.openDevTools();
  }

  mainWindow.on('closed', () => {
    mainWindow = null;
  });

  // 关闭窗口时隐藏而不是退出（支持后台运行）
  mainWindow.on('close', (e) => {
    if (mainWindow) {
      e.preventDefault();
      mainWindow.hide();
      sendLog('info', 'Agent running in background (visible in tray)');
    }
  });
}

app.whenReady().then(createWindow);

// Disable GPU cache to avoid permission errors
app.commandLine.appendSwitch('disable-gpu-shader-disk-cache');
app.commandLine.appendSwitch('disable-gpu-program-cache');

// Global error handlers
process.on('uncaughtException', (err) => {
  console.error('Uncaught Exception:', err);
});

process.on('unhandledRejection', (err) => {
  console.error('Unhandled Rejection:', err);
});

app.on('window-all-closed', () => {
  // 所有窗口关闭时不退出应用（支持后台运行）
  // 窗口被隐藏而不是关闭，所以这个事件不会触发
});

// 当应用被激活时（如点击托盘图标）
app.on('activate', () => {
  if (BrowserWindow.getAllWindows().length === 0) {
    createWindow();
  } else if (mainWindow && mainWindow.isMinimized()) {
    mainWindow.restore();
    mainWindow.show();
  } else if (mainWindow && !mainWindow.isVisible()) {
    mainWindow.show();
    mainWindow.focus();
  }
});

// IPC handlers
ipcMain.handle('get-config', async () => {
  // Try userData first, then fallback to app.asar for default
  const userDataPath = app.getPath('userData');
  const configPath = path.join(userDataPath, 'config.json');

  try {
    const configData = await readFile(configPath, 'utf-8');
    return JSON.parse(configData);
  } catch (err) {
    // Try to get default config from app.asar
    try {
      const defaultConfigPath = path.join(__dirname, '../src/config/config.json');
      const defaultData = await readFile(defaultConfigPath, 'utf-8');
      return JSON.parse(defaultData);
    } catch {
      return {
        serverUrl: 'http://localhost:3000',
        name: 'My Dev Machine',
        anthropicApiKey: '',
        rootWorkspacePath: getDefaultRootPath()
      };
    }
  }
});

ipcMain.handle('save-config', async (event, config) => {
  // Always save to userData directory, not app.asar (which is read-only)
  const userDataPath = app.getPath('userData');
  fs.mkdirSync(userDataPath, { recursive: true });
  const configPath = path.join(userDataPath, 'config.json');
  await writeFile(configPath, JSON.stringify(config, null, 2));

  // Also update in-memory config for get-config
  // (get-config will read from userData now)
  return { success: true };
});

ipcMain.handle('select-directory', async () => {
  const focusedWindow = BrowserWindow.getFocusedWindow();
  if (!focusedWindow) {
    throw new Error('No focused window');
  }
  const result = await dialog.showOpenDialog(focusedWindow, {
    properties: ['openDirectory'],
    title: 'Select Root Workspace Path'
  });
  if (!result.canceled && result.filePaths.length > 0) {
    return result.filePaths[0];
  }
  return null;
});

// Agent control handlers
ipcMain.on('start-agent', () => {
  startAgent();
});

ipcMain.on('stop-agent', () => {
  stopAgent();
});

// Cleanup on app quit
app.on('before-quit', () => {
  console.log('[App] Quitting, cleaning up...');

  // Stop embedded agent instance
  if (agentInstance) {
    console.log('[App] Stopping agent instance...');
    try {
      agentInstance.stop();
    } catch (e) {
      // Ignore
    }
    agentInstance = null;
  }

  // Kill agent process forcefully (dev mode)
  if (agentProcess) {
    console.log('[App] Killing agent process...');
    try {
      agentProcess.kill('SIGKILL');  // Force kill, no graceful shutdown
    } catch (e) {
      // Already dead
    }
    agentProcess = null;
  }

  // Destroy tray
  if (tray) {
    tray.destroy();
    tray = null;
  }

  console.log('[App] Cleanup complete');
});
