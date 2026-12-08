import fs from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';
import { env } from '../config/env.js';

let dbInstance = null;

/**
 * Initialize and return the singleton SQLite database connection.
 */
export function getDatabase() {
  if (dbInstance) {
    return dbInstance;
  }

  const dbDir = path.dirname(env.databasePath);
  fs.mkdirSync(dbDir, { recursive: true });

  const db = new Database(env.databasePath);
  db.pragma('foreign_keys = ON');
  db.pragma('journal_mode = WAL');
  db.pragma('synchronous = NORMAL');
  db.pragma('busy_timeout = 5000');

  dbInstance = db;
  return dbInstance;
}

/**
 * Verify database connectivity and foreign key enforcement.
 */
export function checkDatabaseHealth() {
  const db = getDatabase();
  const row = db.prepare('SELECT 1 AS ok').get();
  const fk = db.pragma('foreign_keys', { simple: true });
  return {
    connected: row?.ok === 1,
    foreignKeysEnabled: fk === 1,
    databasePath: env.databasePath,
  };
}

/**
 * Close the SQLite database connection cleanly on shutdown.
 */
export function closeDatabase() {
  if (dbInstance) {
    dbInstance.close();
    dbInstance = null;
  }
}
