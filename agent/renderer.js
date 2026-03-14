// Agent state
let agentState = {
  connectionStatus: 'offline',
  deviceCode: '',
  config: {
    serverUrl: 'http://localhost:3000',
    name: 'My Dev Machine',
    anthropicApiKey: '',
    rootWorkspacePath: 'E:\\'
  }
};

// DOM elements
const elements = {
  connectionStatus: document.getElementById('connectionStatus'),
  deviceCode: document.getElementById('deviceCode'),
  deviceName: document.getElementById('deviceName'),
  apiKey: document.getElementById('apiKey'),
  rootPath: document.getElementById('rootPath'),
  selectPath: document.getElementById('selectPath'),
  saveConfig: document.getElementById('saveConfig'),
  startBtn: document.getElementById('startBtn'),
  stopBtn: document.getElementById('stopBtn'),
  logContainer: document.getElementById('logContainer'),
  clearLogs: document.getElementById('clearLogs')
};

// Initialize
async function init() {
  addLog('info', 'Agent UI starting...');

  // Load config
  try {
    const config = await window.electronAPI.getConfig();
    agentState.config = config;
    updateConfigUI();
    // Show device code from config
    if (config.deviceCode) {
      setDeviceCode(config.deviceCode);
    }
    addLog('success', 'Configuration loaded');
  } catch (err) {
    addLog('error', `Failed to load config: ${err.message}`);
  }

  // Setup event listeners
  elements.saveConfig.addEventListener('click', saveConfig);
  elements.clearLogs.addEventListener('click', clearLogs);
  elements.selectPath.addEventListener('click', selectPath);
  elements.startBtn.addEventListener('click', startAgent);
  elements.stopBtn.addEventListener('click', stopAgent);

  // Allow clicking rootPath input to also open directory picker
  elements.rootPath.addEventListener('click', selectPath);

  // Don't auto-start - wait for user to click button
}

function updateConfigUI() {
  elements.deviceName.value = agentState.config.name || '';
  elements.apiKey.value = agentState.config.anthropicApiKey || '';
  elements.rootPath.value = agentState.config.rootWorkspacePath || '';
}

async function selectPath() {
  try {
    const path = await window.electronAPI.selectDirectory();
    if (path) {
      elements.rootPath.value = path;
    }
  } catch (err) {
    addLog('error', `Failed to select directory: ${err.message}`);
  }
}

async function saveConfig() {
  // Keep all existing fields, only update editable ones
  const apiKeyValue = elements.apiKey.value.trim();
  const config = {
    ...agentState.config,  // Keep existing fields (deviceCode, deviceId, deviceToken, etc.)
    name: elements.deviceName.value.trim(),
    anthropicApiKey: apiKeyValue,
    rootWorkspacePath: elements.rootPath.value.trim()
  };

  if (!config.name) {
    addLog('error', 'Device name is required');
    return;
  }

  if (!config.rootWorkspacePath) {
    addLog('error', 'Root workspace path is required');
    return;
  }

  try {
    await window.electronAPI.saveConfig(config);
    agentState.config = config;
    addLog('success', 'Configuration saved.');
  } catch (err) {
    addLog('error', `Failed to save config: ${err.message}`);
  }
}

function clearLogs() {
  elements.logContainer.innerHTML = '';
  addLog('info', 'Logs cleared');
}

function addLog(type, message) {
  const entry = document.createElement('div');
  entry.className = `log-entry ${type}`;

  const timestamp = new Date().toLocaleTimeString();
  entry.innerHTML = `<span class="timestamp">${timestamp}</span>${escapeHtml(message)}`;

  elements.logContainer.appendChild(entry);

  // Auto-scroll to bottom
  elements.logContainer.scrollTop = elements.logContainer.scrollHeight;

  // Limit log entries
  while (elements.logContainer.children.length > 500) {
    elements.logContainer.removeChild(elements.logContainer.firstChild);
  }
}

function escapeHtml(text) {
  const div = document.createElement('div');
  div.textContent = text;
  return div.innerHTML;
}

function updateConnectionStatus(status) {
  agentState.connectionStatus = status;
  elements.connectionStatus.className = `status-dot ${status}`;
}

function setDeviceCode(code) {
  agentState.deviceCode = code;
  elements.deviceCode.textContent = code;
}

// Listen for updates from agent
window.electronAPI.onDeviceCode((event, code) => {
  setDeviceCode(code);
  addLog('info', `Device code: ${code}`);
});

window.electronAPI.onStatusChange((event, status) => {
  addLog('info', `Status: ${status}`);
});

window.electronAPI.onLog((event, log) => {
  const { type, message } = log;
  addLog(type || 'info', message);
});

// Start agent in background
async function startAgent() {
  addLog('info', 'Starting agent...');
  updateConnectionStatus('offline');
  try {
    await window.electronAPI.startAgent();
  } catch (err) {
    addLog('error', `Failed to start: ${err.message}`);
  }
}

// Stop agent
async function stopAgent() {
  addLog('info', 'Stopping agent...');
  try {
    await window.electronAPI.stopAgent();
  } catch (err) {
    addLog('error', `Failed to stop: ${err.message}`);
  }
}

// Initialize on load
init();
