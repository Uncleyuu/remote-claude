import chalk from 'chalk';
import ora from 'ora';
import fs from 'fs-extra';
import path from 'path';
import { fileURLToPath } from 'url';
import { dirname } from 'path';

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);

import { SocketClient } from './transport/socket.js';
import { ClaudeSession } from './session/claude_sdk.js';
import { FileReader } from './file/reader.js';

// Custom fetch with timeout
async function fetchWithTimeout(url, options = {}, timeout = 30000) {
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), timeout);

  try {
    const response = await fetch(url, {
      ...options,
      signal: controller.signal
    });
    clearTimeout(timeoutId);
    return response;
  } catch (err) {
    clearTimeout(timeoutId);
    if (err.name === 'AbortError') {
      throw new Error(`Request timeout after ${timeout}ms`);
    }
    throw err;
  }
}

class RemoteClaudeAgent {
  constructor(configPath = null) {
    this.config = null;
    this.socketClient = null;
    this.claudeSession = null;
    this.fileReader = null;
    this.configPath = configPath || path.join(__dirname, 'config/config.json');
  }

  async loadConfig() {
    const configPath = this.configPath;

    try {
      const configData = await fs.readFile(configPath, 'utf-8');
      this.config = JSON.parse(configData);
      return this.config;
    } catch (err) {
      console.error(chalk.red('Failed to load config'));
      throw err;
    }
  }

  async saveConfig() {
    await fs.writeFile(this.configPath, JSON.stringify(this.config, null, 2));
  }

  watchConfig() {
    // Debounce config reload
    let reloadTimeout = null;
    fs.watch(this.configPath, (eventType, filename) => {
      if (eventType === 'change') {
        if (reloadTimeout) clearTimeout(reloadTimeout);
        reloadTimeout = setTimeout(() => {
          this.reloadConfig();
          reloadTimeout = null;
        }, 500); // Wait 500ms to avoid multiple reloads
      }
    });
  }

  async reloadConfig() {
    try {
      const oldName = this.config?.name;
      const oldRootPath = this.config?.rootWorkspacePath;

      await this.loadConfig();

      const newName = this.config.name;
      const newRootPath = this.config.rootWorkspacePath;

      console.log(chalk.yellow(`[Agent] Config reload: name "${oldName}" → "${newName}"`));

      // Check if name changed
      if (oldName !== newName && this.socketClient) {
        console.log(chalk.green(`[Agent] Device name changed: ${oldName} → ${newName}`));
        console.log(chalk.yellow(`[Agent] Sending device_info_update to server, deviceId: ${this.config.deviceId}`));
        // Notify server about the name change
        if (this.socketClient.socket) {
          this.socketClient.socket.emit('agent:device_info_update', {
            deviceId: this.config.deviceId,
            name: newName
          });
          console.log(chalk.green('[Agent] device_info_update sent'));
        } else {
          console.log(chalk.red('[Agent] Socket not connected, cannot send update'));
        }
      }

      // Update root workspace path
      if (oldRootPath !== newRootPath) {
        console.log(chalk.green(`[Agent] Root workspace path changed: ${oldRootPath} → ${newRootPath}`));
        this.rootWorkspacePath = newRootPath || 'E:\\';
        if (this.fileReader) {
          this.fileReader.addAllowedPath(this.rootWorkspacePath);
        }
        // Notify mobile clients about root path change
        if (this.socketClient?.socket) {
          this.socketClient.socket.emit('agent:root_path_changed', {
            oldPath: oldRootPath,
            newPath: newRootPath
          });
          console.log(chalk.yellow('[Agent] Notified mobile clients about root path change'));
        }
      }

      console.log(chalk.green('[Agent] Configuration reloaded'));
    } catch (err) {
      console.error(chalk.red('[Agent] Failed to reload config:'), err.message);
    }
  }

  async registerDevice() {
    const spinner = ora('Registering device...').start();

    try {
      const response = await fetchWithTimeout(
        `${this.config.serverUrl}/api/device/register`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ name: this.config.name })
        },
        30000
      );

      if (!response.ok) {
        const errorData = await response.json().catch(() => ({}));
        throw new Error(errorData.error || `Registration failed: ${response.status}`);
      }

      const data = await response.json();

      this.config.deviceId = data.deviceId;
      this.config.deviceCode = data.deviceCode;
      this.config.deviceToken = data.deviceToken;
      await this.saveConfig();

      spinner.succeed(chalk.green(`Device registered!`));
      console.log('');
      console.log(chalk.bold('Your Device Code: ') + chalk.cyan.bgWhite(` ${this.config.deviceCode} `));
      console.log('');
      console.log('Enter this code in the mobile app to connect.');
      console.log('');

    } catch (err) {
      spinner.fail(chalk.red('Registration failed'));
      if (err.message.includes('ECONNREFUSED') || err.message.includes('fetch failed')) {
        console.error(chalk.red('Cannot connect to server. Make sure the server is running at:'), chalk.yellow(this.config.serverUrl));
      } else {
        console.error(chalk.red(err.message));
      }
      throw err;
    }
  }

  async start() {
    console.log('');
    console.log(chalk.cyan('Remote Claude Agent'));
    console.log(chalk.gray('━'.repeat(30)));
    console.log('');

    await this.loadConfig();

    // Watch config file for changes
    this.watchConfig();

    // Check if device is already registered
    if (!this.config.deviceCode) {
      await this.registerDevice();
    } else {
      console.log(chalk.gray(`Device: ${this.config.name}`));
      console.log(chalk.gray(`Device Code: ${chalk.cyan(this.config.deviceCode)}`));
      console.log(chalk.gray(`Server: ${chalk.yellow(this.config.serverUrl)}`));
      console.log('');
    }

    // Initialize file reader
    this.fileReader = new FileReader();
    // Add root workspace path if configured (default to E:\)
    this.rootWorkspacePath = this.config.rootWorkspacePath || 'E:\\';
    console.log(`[File] Root workspace path: ${this.rootWorkspacePath}`);
    this.fileReader.addAllowedPath(this.rootWorkspacePath);
    console.log(`[File] Allowed paths:`, Array.from(this.fileReader.allowedPaths));

    // Initialize Claude session with tool use callback
    this.claudeSession = new ClaudeSession(
      (output) => this.handleClaudeOutput(output),
      (exitCode) => this.handleClaudeExit(exitCode),
      (toolEvent) => this.handleToolUse(toolEvent)  // 工具使用事件
    );

    // Set API key from config only (not from environment)
    const apiKey = this.config.anthropicApiKey;
    if (apiKey) {
      this.claudeSession.setApiKey(apiKey);
      console.log('[Agent] API key configured');
    } else {
      console.warn('[Agent] Warning: No API key in config');
    }

    // Connect to server
    this.socketClient = new SocketClient(this.config, {
      onRegistered: (deviceId, deviceToken) => {
        console.log(chalk.green(`✓ Connected to server as: ${deviceId}`));
        this.socketClient.sendClaudeStatus('ready');
      },
      onDisconnect: () => {
        console.log(chalk.yellow('Disconnected from server'));
      },
      onError: (message) => {
        console.error(chalk.red(`Error: ${message}`));
      },
      onStartClaude: (projectPath) => {
        console.log(chalk.blue(`[Agent] Starting Claude...`));
        console.log(chalk.gray(`[Agent] Received projectPath: "${projectPath}"`));
        const actualPath = projectPath || this.config.defaultProjectPath || process.cwd();
        console.log(chalk.gray(`[Agent] Using actualPath: "${actualPath}"`));
        this.fileReader.addAllowedPath(actualPath);
        this.claudeSession.start(actualPath);
        // Don't send 'running' yet - wait for first output
        // Status remains 'ready' until Claude actually produces output
      },
      onStopClaude: async () => {
        console.log(chalk.blue('Aborting current Claude response...'));
        await this.claudeSession.abortCurrent();
      },
      onInput: async (input, workspacePath) => {
        console.log(chalk.yellow(`[Agent] Received input: "${input}"`));
        console.log(chalk.yellow(`[Agent] Workspace path: ${workspacePath}`));
        try {
          const success = await this.claudeSession.sendInput(input);
          if (!success) {
            console.error(chalk.red('[Agent] Failed to send input - Claude not running'));
            // Claude is not running, send error
            this.socketClient.sendClaudeOutput('error', 'Claude is not running');
          } else {
            console.log(chalk.green('[Agent] Input sent successfully'));
          }
        } catch (err) {
          console.error(chalk.red(`[Agent] onInput error: ${err.message}`));
          console.error(chalk.red(`[Agent] Error stack: ${err.stack}`));
          this.socketClient.sendClaudeOutput('error', `Input error: ${err.message}`);
        }
      },
      onGetFileTree: async (dirPath) => {
        try {
          const actualPath = dirPath || this.config.defaultProjectPath || process.cwd();
          this.fileReader.addAllowedPath(actualPath);
          const tree = await this.fileReader.getFileTree(actualPath);
          this.socketClient.sendFileTree(tree);
        } catch (err) {
          this.socketClient.sendClaudeOutput('error', err.message);
        }
      },
      onGetFileContent: async (filePath) => {
        try {
          const actualPath = filePath || this.config.defaultProjectPath || process.cwd();
          this.fileReader.addAllowedPath(actualPath);
          const content = await this.fileReader.getFileContent(actualPath);
          this.socketClient.sendFileContent(content);
        } catch (err) {
          console.error(`[Agent] Failed to get file content:`, err.message);
          this.socketClient.sendFileError(err.message);
        }
      },
      onBrowseRootWorkspace: async (relativePath = '') => {
        try {
          const fullPath = path.join(this.rootWorkspacePath, relativePath);
          console.log(`[File] Browsing root workspace: relative="${relativePath}", full="${fullPath}"`);
          this.fileReader.addAllowedPath(fullPath);
          const tree = await this.fileReader.getFileTree(fullPath);
          console.log(`[File] Got ${tree.children?.length || 0} items, sending file_tree event`);
          console.log(`[File] Tree path: ${tree.path}, name: ${tree.name}`);
          this.socketClient.sendFileTree(tree);
        } catch (err) {
          console.error(`[File] Error browsing: ${err.message}`);
          this.socketClient.sendClaudeOutput('error', err.message);
        }
      },
      onGetWorkspaceDirList: async (relativePath = '') => {
        try {
          const fullPath = path.join(this.rootWorkspacePath, relativePath);
          console.log(`[File] Getting dir list: ${fullPath}`);
          this.fileReader.addAllowedPath(fullPath);
          const tree = await this.fileReader.getFileTree(fullPath);
          const list = tree.children?.map(child => ({
            name: child.name,
            path: child.path,
            type: child.type
          })) || [];
          console.log(`[File] Returning ${list.length} items`);
          this.socketClient.sendDirList(list);
        } catch (err) {
          console.error(`[File] Error getting dir list: ${err.message}`);
          this.socketClient.sendClaudeOutput('error', err.message);
        }
      }
    });

    this.socketClient.connect();
    this.socketClient.startHeartbeat();

    // Handle graceful shutdown
    process.on('SIGINT', () => this.shutdown());
    process.on('SIGTERM', () => this.shutdown());
  }

  handleClaudeOutput(output) {
    // 记录所有thinking_delta消息（带精确时间戳）
    if (output.type === 'thinking_delta') {
      const textData = (output.data || '').toString();
      const textPreview = textData.substring(0, 50);
      const now = Date.now();
      const timestamp = new Date(now).toISOString().split('T')[1].substring(0, 12);
      console.log(`[${timestamp}] [Agent] 🚀 SENDING thinking_delta (requestId: ${output.requestId}), length: ${textData.length}`);
    }

    if (this.socketClient) {
      // 某些消息类型需要额外的字段（如 requestId, tool, status, details, result）
      const needsRequestId = [
        'thinking_start', 'thinking_delta', 'thinking_end', 'thinking_aborted',
        'tool_action', 'final'
      ].includes(output.type);

      if (needsRequestId) {
        this.socketClient.sendClaudeOutput(output.type, output.data, output.requestId, output);
      } else {
        this.socketClient.sendClaudeOutput(output.type, output.data);
      }
    }
    // When Claude truly starts running, send status
    if (output.type === 'running') {
      if (this.socketClient) {
        this.socketClient.sendClaudeStatus('running');
      }
    }
    // Also log locally for debugging
    if (output.type === 'error') {
      console.error(chalk.red(output.data));
    } else if (output.type === 'status') {
      console.log(chalk.blue(output.data));
    }
  }

  handleClaudeExit(exitCode) {
    console.log(chalk.yellow(`Claude exited with code: ${exitCode}`));
    if (this.socketClient) {
      this.socketClient.sendClaudeStatus('stopped');
    }
  }

  handleToolUse(toolEvent) {
    // 发送工具使用事件到手机端
    if (this.socketClient) {
      this.socketClient.sendToolUse(toolEvent);
    }
    // 本地日志
    if (toolEvent.type === 'tool_start') {
      console.log(chalk.blue(`[Tool] Starting: ${toolEvent.tool}`));
    } else if (toolEvent.type === 'tool_complete') {
      console.log(chalk.green(`[Tool] Completed: ${toolEvent.tool}`));
    }
  }

  shutdown(options = {}) {
    const { noExit = false } = options;
    console.log(chalk.yellow('\nShutting down...'));
    if (this.claudeSession) {
      this.claudeSession.stop();
    }
    if (this.socketClient) {
      this.socketClient.disconnect();
    }
    // Don't exit if running inside Electron (packaged mode)
    if (!noExit && !process.env.ELECTRON_MANUAL_START) {
      process.exit(0);
    }
  }

  // Separate stop method for Electron (doesn't exit process)
  stop() {
    console.log(chalk.yellow('\nStopping agent...'));
    if (this.claudeSession) {
      this.claudeSession.stop();
    }
    if (this.socketClient) {
      this.socketClient.disconnect();
    }
  }
}

// Export for external use
export { RemoteClaudeAgent };

// Start the agent
// Set AGENT_CONFIG environment variable to use a custom config file
// Skip auto-start if ELECTRON_MANUAL_START is set (for Electron packaged mode)
const configPath = process.env.AGENT_CONFIG;
const agent = new RemoteClaudeAgent(configPath);

if (!process.env.ELECTRON_MANUAL_START) {
  // Auto-start for CLI mode
  agent.start().catch(err => {
    console.error(chalk.red('Failed to start agent:'), err.message);
    process.exit(1);
  });
} else {
  // Manual start mode - agent is created but not started
  console.log('[Agent] Manual start mode - agent instance ready');
}
