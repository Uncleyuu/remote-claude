import { joinDeviceRoom, leaveDeviceRoom, getMobileSocketsInRoom, getAgentSocketForDevice, setAgentSocket, removeAgentSocket } from './rooms.js';
import { deviceQueries } from '../db/sqlite.js';

// Store Claude status for each device (in memory)
const deviceClaudeStatus = new Map();

// Get Claude status for a device, default to 'ready'
function getClaudeStatus(deviceId) {
  return deviceClaudeStatus.get(deviceId) || 'ready';
}

// Set Claude status for a device
function setClaudeStatus(deviceId, status) {
  deviceClaudeStatus.set(deviceId, status);
  console.log(`[Server] Device ${deviceId} Claude status: ${status}`);
}

export function setupSocketHandlers(io) {
  io.on('connection', (socket) => {
    console.log(`Socket connected: ${socket.id}`);

    // Agent registers with device code
    socket.on('agent:register', async ({ deviceCode }) => {
      try {
        const device = deviceQueries.findByCode.get(deviceCode);

        if (!device) {
          socket.emit('error', { message: 'Invalid device code' });
          return;
        }

        console.log(`[Agent] Before register - status: ${device.status}`);

        // Check if device was offline before
        const wasOffline = device.status !== 'online';

        // Update device status to online
        deviceQueries.updateStatus.run('online', device.id);

        // Set Claude status to ready when agent registers
        setClaudeStatus(device.id, 'ready');

        // Store agent socket mapping
        setAgentSocket(device.id, socket);
        socket.data.deviceId = device.id;
        socket.data.deviceToken = device.device_token;

        socket.join(`agent:${device.id}`);
        socket.emit('agent:registered', {
          deviceId: device.id,
          deviceToken: device.device_token,
        });

        // Notify mobile clients in the room
        io.to(`device:${device.id}`).emit('claude_status', {
          status: 'ready',
          deviceId: device.id
        });

        // If device was offline and now online, broadcast to all mobile clients
        if (wasOffline) {
          io.emit('device_status_changed', {
            deviceId: device.id,
            status: 'online'
          });
          console.log(`📢 [Server] Broadcasting: Device ${device.id} (${device.name}) is now online`);
        }

        console.log(`[Agent] Registered: ${device.id} (${device.name})`);
      } catch (err) {
        socket.emit('error', { message: err.message });
      }
    });

    // Agent heartbeat
    socket.on('agent:heartbeat', () => {
      if (socket.data.deviceId) {
        deviceQueries.updateHeartbeat.run('online', socket.data.deviceId);
      }
    });

    // Agent device info update (e.g., name change)
    socket.on('agent:device_info_update', async ({ deviceId, name }) => {
      try {
        // Update device name in database
        deviceQueries.updateName.run(name, deviceId);
        console.log(`[Server] Device ${deviceId} name updated to: ${name}`);

        // Broadcast to all mobile clients
        io.emit('device_info_updated', { deviceId, name });
      } catch (err) {
        console.error('[Server] Failed to update device info:', err);
      }
    });

    // Agent root path changed
    socket.on('agent:root_path_changed', async ({ oldPath, newPath }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      console.log(`[Server] Device ${deviceId} root path changed: ${oldPath} → ${newPath}`);

      // Notify mobile clients in the device room
      io.to(`device:${deviceId}`).emit('root_path_changed', {
        deviceId,
        oldPath,
        newPath
      });
    });

    // Mobile client joins device room
    socket.on('mobile:join', async ({ deviceToken }) => {
      try {
        console.log(`[Server] Received mobile:join with token: ${deviceToken?.substring(0, 10)}...`);
        const device = deviceQueries.findByToken.get(deviceToken);

        if (!device) {
          console.log(`[Server] Invalid device token`);
          socket.emit('error', { message: 'Invalid device token' });
          return;
        }

        console.log(`[Server] Mobile joining device: ${device.id} (${device.name})`);
        socket.data.deviceId = device.id;
        socket.data.deviceToken = deviceToken;
        socket.data.isMobile = true;

        socket.join(`device:${device.id}`);
        joinDeviceRoom(device.id, socket.id);

        // Return Claude status, not device status
        socket.emit('mobile:joined', {
          deviceId: device.id,
          deviceName: device.name,
          status: getClaudeStatus(device.id)
        });

        console.log(`[Server] Emitted mobile:joined for device: ${device.id}, Claude status: ${getClaudeStatus(device.id)}`);
      } catch (err) {
        console.log(`[Server] Error in mobile:join: ${err.message}`);
        socket.emit('error', { message: err.message });
      }
    });

    // Forward message from mobile to agent
    socket.on('send_message', async ({ content, workspacePath }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      const agentSocket = getAgentSocketForDevice(deviceId, io);

      if (agentSocket) {
        agentSocket.emit('send_input', { input: content, workspacePath });
      } else {
        socket.emit('error', { message: 'Device offline' });
      }
    });

    // Start Claude from mobile
    socket.on('start_claude', async ({ projectPath }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      const agentSocket = getAgentSocketForDevice(deviceId, io);

      if (agentSocket) {
        agentSocket.emit('start_claude', { projectPath });
      } else {
        socket.emit('error', { message: 'Device offline' });
      }
    });

    // Stop Claude from mobile
    socket.on('stop_claude', async () => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      const agentSocket = getAgentSocketForDevice(deviceId, io);

      if (agentSocket) {
        agentSocket.emit('stop_claude');
      }
    });

    // Get file tree
    socket.on('get_file_tree', async ({ path }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      const agentSocket = getAgentSocketForDevice(deviceId, io);

      if (agentSocket) {
        agentSocket.emit('get_file_tree', { path });
      }
    });

    // Get file content
    socket.on('get_file_content', async ({ filePath }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      const agentSocket = getAgentSocketForDevice(deviceId, io);

      if (agentSocket) {
        agentSocket.emit('get_file_content', { filePath });
      }
    });

    // Browse root workspace for adding new workspace
    socket.on('browse_root_workspace', async ({ path }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      const agentSocket = getAgentSocketForDevice(deviceId, io);

      if (agentSocket) {
        console.log(`[Server] Forwarding browse_root_workspace to agent, path: "${path}"`);
        agentSocket.emit('browse_root_workspace', { path });
      } else {
        console.log(`[Server] No agent socket for device ${deviceId}, sending error`);
        socket.emit('file_tree', { tree: { error: 'Device offline' } });
      }
    });

    // Get directory list for workspace browsing
    socket.on('get_workspace_dir_list', async ({ path }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      const agentSocket = getAgentSocketForDevice(deviceId, io);

      if (agentSocket) {
        agentSocket.emit('get_workspace_dir_list', { path });
      }
    });

    // Agent forwards Claude output
    socket.on('agent:claude_output', async (payload) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      // 记录thinking_delta消息的转发（带精确时间戳）
      if (payload.type === 'thinking_delta') {
        const now = Date.now();
        const timestamp = new Date(now).toISOString().split('T')[1].substring(0, 12);
        const textPreview = (payload.data || '').toString().substring(0, 50);
        console.log(`[${timestamp}] [Server] 📨 RECEIVED thinking_delta (requestId: ${payload.requestId}), length: ${(payload.data || '').toString().length}: "${textPreview}..."`);
        // 立即转发
        io.to(`device:${deviceId}`).emit('claude_output', payload);
        const afterSend = Date.now();
        console.log(`[${new Date(afterSend).toISOString().split('T')[1].substring(0, 12)}] [Server] ✅ SENT to mobile`);
        return;
      }

      // 记录final消息的大小
      if (payload.type === 'final') {
        const textLength = (payload.data || '').toString().length;
        const timestamp = new Date().toISOString().split('T')[1].substring(0, 12);
        console.log(`[${timestamp}] [Server] Forwarding final (requestId: ${payload.requestId}), text length: ${textLength}`);
      }

      // 转发完整的payload，包括 requestId, tool, status, details, result 等字段
      io.to(`device:${deviceId}`).emit('claude_output', payload);
    });

    // Agent forwards Claude status
    socket.on('agent:claude_status', async ({ status }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      // Store Claude status
      setClaudeStatus(deviceId, status);

      // Forward to mobile clients
      io.to(`device:${deviceId}`).emit('claude_status', { status });
    });

    // Agent sends file tree
    socket.on('agent:file_tree', async ({ tree }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      io.to(`device:${deviceId}`).emit('file_tree', { tree });
    });

    // Agent sends file content
    socket.on('agent:file_content', async (data) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      // Forward all fields to mobile (content, mimeType, isBase64, compressed, originalSize)
      io.to(`device:${deviceId}`).emit('file_content', data);
    });

    // Agent sends directory list
    socket.on('agent:dir_list', async ({ list }) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      io.to(`device:${deviceId}`).emit('dir_list', { list });
    });

    // Agent forwards tool use events
    socket.on('agent:tool_use', async (toolEvent) => {
      const deviceId = socket.data.deviceId;
      if (!deviceId) return;

      io.to(`device:${deviceId}`).emit('tool_use', toolEvent);
    });

    socket.on('disconnect', () => {
      console.log(`Socket disconnected: ${socket.id}`);

      if (socket.data.deviceId) {
        if (socket.data.isMobile) {
          leaveDeviceRoom(socket.data.deviceId, socket.id);
        } else {
          // Agent disconnected
          removeAgentSocket(socket.data.deviceId);

          // Reset Claude status
          setClaudeStatus(socket.data.deviceId, 'offline');

          // Update device status in DB
          deviceQueries.updateStatus.run('offline', socket.data.deviceId);

          // Notify mobile clients - both device status and general broadcast
          io.to(`device:${socket.data.deviceId}`).emit('claude_status', {
            status: 'offline',
            deviceId: socket.data.deviceId
          });

          // Broadcast to all mobile clients for home screen updates
          io.emit('device_status_changed', {
            deviceId: socket.data.deviceId,
            status: 'offline'
          });
        }
      }
    });
  });
}

// Export function to emit device status changes (called by heartbeat monitor)
export function emitDeviceStatusChange(io, deviceId, status) {
  io.emit('device_status_changed', {
    deviceId,
    status
  });
  console.log(`Broadcast: Device ${deviceId} is now ${status}`);
}
