import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { env } from '../config/env.js';
import { closeDatabase, getDatabase } from './connection.js';

function ensureMigrationsTable(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      filename TEXT NOT NULL UNIQUE,
      checksum TEXT NOT NULL,
      applied_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
    );
  `);
}

function sha256(content) {
  return crypto.createHash('sha256').update(content, 'utf8').digest('hex');
}

/**
 * Apply all pending SQL migrations from database/migrations/ in lexical order.
 */
export function runMigrations(db = getDatabase(), migrationsDir = env.migrationsDir) {
  ensureMigrationsTable(db);

  if (!fs.existsSync(migrationsDir)) {
    throw new Error(`Migrations directory not found: ${migrationsDir}`);
  }

  const files = fs
    .readdirSync(migrationsDir)
    .filter((file) => file.endsWith('.sql'))
    .sort((a, b) => a.localeCompare(b));

  const getApplied = db.prepare('SELECT checksum FROM schema_migrations WHERE filename = ?');
  const recordMigration = db.prepare(
    'INSERT INTO schema_migrations (filename, checksum) VALUES (?, ?)'
  );

  const appliedNow = [];

  for (const filename of files) {
    const filePath = path.join(migrationsDir, filename);
    const sql = fs.readFileSync(filePath, 'utf8');
    const checksum = sha256(sql);
    const existing = getApplied.get(filename);

    if (existing) {
      if (existing.checksum !== checksum) {
        throw new Error(
          `Checksum mismatch for already-applied migration "${filename}". Create a new migration file instead of editing applied migrations.`
        );
      }
      continue;
    }

    const applyInTx = db.transaction(() => {
      db.exec(sql);
      recordMigration.run(filename, checksum);
    });

    applyInTx();
    appliedNow.push(filename);
  }

  return {
    totalFiles: files.length,
    appliedNow,
    alreadyAppliedCount: files.length - appliedNow.length,
  };
}

const isDirectExecution =
  process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href;

if (isDirectExecution) {
  try {
    const result = runMigrations();
    console.log(
      `[migrate] Migrations complete. Applied now: ${result.appliedNow.length}, already applied: ${result.alreadyAppliedCount}`
    );
    if (result.appliedNow.length > 0) {
      console.log(`[migrate] Files applied: ${result.appliedNow.join(', ')}`);
    }
  } finally {
    closeDatabase();
  }
}
