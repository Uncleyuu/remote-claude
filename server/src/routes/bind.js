import Router from 'koa-router';
import { nanoid } from 'nanoid';
import { deviceQueries } from '../db/sqlite.js';

const router = new Router({
  prefix: '/api'
});

// POST /api/bind - Bind device using device code
router.post('/bind', async (ctx) => {
  console.log('[POST /api/bind] Request received:', ctx.request.body);
  const { code } = ctx.request.body;

  if (!code) {
    ctx.status = 400;
    ctx.body = { error: 'Device code is required' };
    return;
  }

  const device = deviceQueries.findByCode.get(code.toUpperCase());
  console.log('[POST /api/bind] Device found:', device ? 'yes' : 'no');

  if (!device) {
    ctx.status = 404;
    ctx.body = { error: 'Invalid device code' };
    return;
  }

  ctx.body = {
    deviceId: device.id,
    deviceToken: device.device_token,
    name: device.name
  };
  console.log('[POST /api/bind] Response sent');
});

// GET /api/devices - Get list of devices
router.get('/devices', async (ctx) => {
  const token = ctx.headers.authorization?.replace('Bearer ', '');

  if (!token) {
    ctx.status = 401;
    ctx.body = { error: 'Authorization required' };
    return;
  }

  const device = deviceQueries.findByToken.get(token);

  if (!device) {
    ctx.status = 401;
    ctx.body = { error: 'Invalid token' };
    return;
  }

  const devices = deviceQueries.getOnlineDevices.all();
  ctx.body = devices;
});

// GET /api/devices/status - Get all devices with their status
router.get('/devices/status', async (ctx) => {
  const devices = deviceQueries.getAllDevices.all();

  console.log(`[API] GET /devices/status - returning ${devices.length} devices`);

  // Return device code only for devices that are online (for security)
  const devicesWithStatus = devices.map(d => ({
    id: d.id,
    name: d.name,
    status: d.status,
    lastHeartbeat: d.last_heartbeat,
    // Only include token if device was previously bound (checking via localStorage on client)
    isOnline: d.status === 'online'
  }));

  console.log(`[API] Devices: ${devicesWithStatus.map(d => `${d.id}:${d.status}`).join(', ')}`);

  ctx.body = devicesWithStatus;
});

// POST /api/device/register - Register a new device
router.post('/device/register', async (ctx) => {
  console.log('[POST /api/device/register] Request received:', ctx.request.body);
  const { name } = ctx.request.body;

  if (!name) {
    ctx.status = 400;
    ctx.body = { error: 'Device name is required' };
    return;
  }

  // Generate 6-character device code
  const deviceCode = generateDeviceCode();
  const deviceId = nanoid(10);
  const deviceToken = nanoid(32);

  console.log('[POST /api/device/register] Generated:', { deviceCode, deviceId });

  try {
    deviceQueries.create.run(deviceId, name, deviceCode, deviceToken);

    ctx.body = {
      deviceId,
      deviceCode,
      deviceToken,
      name
    };
    console.log('[POST /api/device/register] Device registered successfully');
  } catch (err) {
    console.error('[POST /api/device/register] Error:', err);
    if (err.message && err.message.includes('UNIQUE')) {
      ctx.status = 409;
      ctx.body = { error: 'Device code conflict, please retry' };
    } else {
      ctx.status = 500;
      ctx.body = { error: 'Failed to register device' };
    }
  }
});

function generateDeviceCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let code = '';
  for (let i = 0; i < 6; i++) {
    code += chars[Math.floor(Math.random() * chars.length)];
  }
  return code;
}

export default router;
