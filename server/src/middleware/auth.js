import { deviceQueries } from '../db/sqlite.js';

export async function authMiddleware(ctx, next) {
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

  ctx.state.device = device;
  await next();
}
