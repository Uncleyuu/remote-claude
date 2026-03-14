import { io } from 'socket.io-client';
import chalk from 'chalk';

export class SocketClient {
  constructor(config, handlers) {
    this.config = config;
    this.handlers = handlers;
    this.socket = null;
    this.reconnectAttempts = 0;
    this.maxReconnectAttempts = 10;
  }

  connect() {
    this.socket = io(this.config.serverUrl, {
      reconnection: true,
      reconnectionDelay: 1000,
      reconnectionAttempts: this.maxReconnectAttempts,
      transports: ['websocket'],  // Force WebSocket for streaming
    });

    this.socket.on('connect', () => {
      console.log(chalk.green('Connected to server'));
      this.reconnectAttempts = 0;

      // Register as agent
      this.socket.emit('agent:register', {
        deviceCode: this.config.deviceCode
      });
    });

    this.socket.on('agent:registered', ({ deviceId, deviceToken }) => {
      console.log(chalk.green(`Registered as device: ${deviceId}`));
      this.config.deviceId = deviceId;
      this.config.deviceToken = deviceToken;
      this.handlers.onRegistered?.(deviceId, deviceToken);
    });

    this.socket.on('disconnect', () => {
      console.log(chalk.yellow('Disconnected from server'));
      this.handlers.onDisconnect?.();
    });

    this.socket.on('error', ({ message }) => {
      console.error(chalk.red(`Server error: ${message}`));
      this.handlers.onError?.(message);
    });

    // Claude control messages
    this.socket.on('start_claude', ({ projectPath }) => {
      this.handlers.onStartClaude?.(projectPath);
    });

    this.socket.on('stop_claude', () => {
      this.handlers.onStopClaude?.();
    });

    this.socket.on('send_input', ({ input, workspacePath }) => {
      this.handlers.onInput?.(input, workspacePath);
    });

    // File operations
    this.socket.on('get_file_tree', ({ path }) => {
      this.handlers.onGetFileTree?.(path);
    });

    this.socket.on('get_file_content', ({ filePath }) => {
      this.handlers.onGetFileContent?.(filePath);
    });

    // Workspace operations
    this.socket.on('browse_root_workspace', ({ path }) => {
      this.handlers.onBrowseRootWorkspace?.(path);
    });

    this.socket.on('get_workspace_dir_list', ({ path }) => {
      this.handlers.onGetWorkspaceDirList?.(path);
    });
  }

  sendClaudeOutput(type, data, requestId = null, fullOutput = null) {
    const payload = { type, data };

    // 添加 requestId
    if (requestId !== null && requestId !== undefined) {
      payload.requestId = requestId;
    }

    // 添加其他字段（tool, status, details, result）
    if (fullOutput) {
      if (fullOutput.tool !== undefined) payload.tool = fullOutput.tool;
      if (fullOutput.status !== undefined) payload.status = fullOutput.status;
      if (fullOutput.details !== undefined) payload.details = fullOutput.details;
      if (fullOutput.result !== undefined) payload.result = fullOutput.result;
    }

    this.socket?.emit('agent:claude_output', payload);
  }

  sendClaudeStatus(status) {
    this.socket?.emit('agent:claude_status', { status });
  }

  sendFileTree(tree) {
    this.socket?.emit('agent:file_tree', { tree });
  }

  sendFileContent(data) {
    this.socket?.emit('agent:file_content', data);
  }

  sendFileError(error) {
    this.socket?.emit('agent:file_content', { error: error });
  }

  sendDirList(list) {
    this.socket?.emit('agent:dir_list', { list });
  }

  sendToolUse(toolEvent) {
    this.socket?.emit('agent:tool_use', toolEvent);
  }

  startHeartbeat() {
    this.heartbeatInterval = setInterval(() => {
      this.socket?.emit('agent:heartbeat');
    }, 30000); // Every 30 seconds
  }

  disconnect() {
    if (this.heartbeatInterval) {
      clearInterval(this.heartbeatInterval);
    }
    this.socket?.disconnect();
  }
}
