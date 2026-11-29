import path from 'node:path';
import { fileURLToPath } from 'node:url';
import dotenv from 'dotenv';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const backendRoot = path.resolve(__dirname, '../..');
const repoRoot = path.resolve(backendRoot, '..');

dotenv.config({ path: path.join(backendRoot, '.env'), quiet: true });

function parseInteger(value, fallback) {
  if (value === undefined || value === '') return fallback;
  const parsed = Number.parseInt(value, 10);
  if (Number.isNaN(parsed)) {
    throw new Error(`Invalid integer environment value: "${value}"`);
  }
  return parsed;
}

function parseCorsOrigins(rawValue) {
  if (!rawValue || rawValue.trim() === '') return [];
  return rawValue
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);
}

const rawDbPath = process.env.DATABASE_PATH?.trim() || '../database/data/sentinel_ward.db';
const resolvedDbPath = path.isAbsolute(rawDbPath)
  ? rawDbPath
  : path.resolve(backendRoot, rawDbPath);

const backendSrcRoot = path.resolve(backendRoot, 'src');
if (resolvedDbPath.startsWith(backendSrcRoot + path.sep) || resolvedDbPath === backendSrcRoot) {
  throw new Error('DATABASE_PATH must not be located inside backend/src/');
}

const nodeEnv = process.env.NODE_ENV?.trim() || 'development';
const defaultHost = nodeEnv === 'production' ? '0.0.0.0' : '127.0.0.1';

export const env = Object.freeze({
  nodeEnv,
  port: parseInteger(process.env.PORT, 3000),
  host: process.env.HOST?.trim() || defaultHost,
  trustProxy: nodeEnv === 'production',
  databasePath: resolvedDbPath,
  migrationsDir: path.join(repoRoot, 'database', 'migrations'),
  corsOrigins: parseCorsOrigins(process.env.CORS_ORIGIN),
  telemetryStaleSeconds: parseInteger(process.env.TELEMETRY_STALE_SECONDS, 30),
  auth: Object.freeze({
    jwtSecret: process.env.JWT_SECRET?.trim() || '',
    jwtExpiresIn: process.env.JWT_EXPIRES_IN?.trim() || '8h',
    deviceIngestToken: process.env.DEVICE_INGEST_TOKEN?.trim() || '',
  }),
});
