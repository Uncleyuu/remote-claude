// Room management for Socket.IO
// Each device has its own room: device:{deviceId}

const rooms = new Map(); // deviceId -> Set of socketIds

export function joinDeviceRoom(deviceId, socketId) {
  if (!rooms.has(deviceId)) {
    rooms.set(deviceId, new Set());
  }
  rooms.get(deviceId).add(socketId);
}

export function leaveDeviceRoom(deviceId, socketId) {
  if (rooms.has(deviceId)) {
    rooms.get(deviceId).delete(socketId);
    if (rooms.get(deviceId).size === 0) {
      rooms.delete(deviceId);
    }
  }
}

export function getMobileSocketsInRoom(deviceId, io) {
  const socketIds = rooms.get(deviceId);
  if (!socketIds) return [];

  return Array.from(socketIds)
    .map(id => io.sockets.sockets.get(id))
    .filter(Boolean);
}

export function getAgentSocketForDevice(deviceId, io) {
  // Agent sockets are stored in a separate map
  return agentSockets.get(deviceId);
}

export function setAgentSocket(deviceId, socket) {
  agentSockets.set(deviceId, socket);
}

export function removeAgentSocket(deviceId) {
  agentSockets.delete(deviceId);
}

const agentSockets = new Map(); // deviceId -> socket

export { agentSockets };
