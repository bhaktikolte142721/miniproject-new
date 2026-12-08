import { defineConfig, loadEnv } from 'vite';
import react from '@vitejs/plugin-react';

export default defineConfig(({ mode }) => {
  const { SENTINEL_DEV_API_TARGET } = loadEnv(mode, process.cwd(), 'SENTINEL_DEV_');
  const target = SENTINEL_DEV_API_TARGET || 'http://127.0.0.1:3000';
  return {
    plugins: [react()],
    server: {
      host: 'localhost',
      port: 5173,
      strictPort: true,
      proxy: {
        '/api': { target },
        '/ws': { target, ws: true },
      },
    },
  };
});
