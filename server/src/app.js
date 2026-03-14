import Koa from 'koa';
import cors from '@koa/cors';
import bodyParser from 'koa-bodyparser';
import { createServer } from 'http';
import { Server as SocketIOServer } from 'socket.io';
import { initDatabase, deviceQueries } from './db/sqlite.js';
import statusRouter from './routes/status.js';
import bindRouter from './routes/bind.js';
import { setupSocketHandlers, emitDeviceStatusChange } from './socket/handler.js';

const PORT = process.env.PORT || 3000;

// Initialize database first
await initDatabase();

// Create Koa app
const app = new Koa();

// Create HTTP server
const httpServer = createServer(app.callback());

// Setup Socket.IO with streaming-optimized configuration
const io = new SocketIOServer(httpServer, {
  cors: { origin: '*' },
  transports: ['websocket'],  // Force WebSocket to avoid HTTP polling buffering
  pingTimeout: 60000,
  pingInterval: 25000,
  maxHttpBufferSize: 1e8,  // 100MB - 增加缓冲区大小
});

// Middleware
app.use(cors());
app.use(bodyParser());

// Request logging
app.use(async (ctx, next) => {
  console.log(`${ctx.method} ${ctx.url}`);
  await next();
});

// Error handler
app.use(async (ctx, next) => {
  try {
    await next();
  } catch (err) {
    ctx.status = err.status || 500;
    ctx.body = { error: err.message };
    console.error('Error:', err.message);
  }
});

// Routes
app.use(statusRouter.routes());
app.use(statusRouter.allowedMethods());
app.use(bindRouter.routes());
app.use(bindRouter.allowedMethods());

// Setup Socket.IO handlers
setupSocketHandlers(io);

// Heartbeat timeout checker - mark devices as offline if no heartbeat for 60 seconds
const HEARTBEAT_TIMEOUT = 60; // seconds
const CHECK_INTERVAL = 10; // seconds

setInterval(() => {
  try {
    // First, get devices that will be marked as offline
    const timedOutDevices = deviceQueries.getTimedOutDevices.all(HEARTBEAT_TIMEOUT);

    if (timedOutDevices.length > 0) {
      console.log(`[Heartbeat] ${timedOutDevices.length} device(s) timed out`);
    }

    // Mark them as offline in database
    deviceQueries.markOfflineDevices.run(HEARTBEAT_TIMEOUT);

    // Notify all mobile clients about the status changes
    for (const device of timedOutDevices) {
      emitDeviceStatusChange(io, device.id, 'offline');
    }
  } catch (err) {
    console.error('Heartbeat check error:', err.message);
  }
}, CHECK_INTERVAL * 1000);

console.log(`[Server] Heartbeat monitor: checking every ${CHECK_INTERVAL}s, timeout after ${HEARTBEAT_TIMEOUT}s`);

// Start server
httpServer.listen(PORT, () => {
  console.log(`Remote Claude Server running on port ${PORT}`);
  console.log(`Socket.IO server ready`);
});
