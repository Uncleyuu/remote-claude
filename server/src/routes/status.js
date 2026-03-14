import Router from 'koa-router';

const router = new Router();

// GET / - Server status
router.get('/', async (ctx) => {
  console.log('[GET /] Request received');
  ctx.body = {
    status: 'ok',
    service: 'Remote Claude Code Server',
    version: '1.0.0',
    endpoints: {
      register: 'POST /api/device/register',
      bind: 'POST /api/bind',
      devices: 'GET /api/devices'
    }
  };
  console.log('[GET /] Response sent');
});

export default router;
