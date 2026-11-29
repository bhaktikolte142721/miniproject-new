import cors from 'cors';
import express from 'express';
import { buildCorsOptions } from './config/cors.js';
import { env } from './config/env.js';
import { errorHandler, notFoundHandler } from './middleware/errorHandler.js';
import { createApiRouter } from './routes/index.js';

export function createApp({ getRealtime = () => null, getRealtimeClientCount = () => 0 } = {}) {
  const app = express();

  app.disable('x-powered-by');
  if (env.trustProxy) {
    app.set('trust proxy', 1);
  }
  app.use(cors(buildCorsOptions()));
  app.use(express.json({ limit: '64kb' }));

  app.use('/api', createApiRouter({ getRealtime, getRealtimeClientCount }));

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}
