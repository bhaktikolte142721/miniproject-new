import { closeDatabase, getDatabase } from './connection.js';
import { runMigrations } from './migrate.js';
import { createUser } from '../services/authService.js';

async function main() {
  const username = process.env.ADMIN_USERNAME?.trim();
  const password = process.env.ADMIN_PASSWORD;
  const fullName = process.env.ADMIN_FULL_NAME?.trim();
  const email = process.env.ADMIN_EMAIL?.trim() || null;

  if (!username || !password || !fullName) {
    console.error(
      'Missing required environment variables: ADMIN_USERNAME, ADMIN_PASSWORD, ADMIN_FULL_NAME'
    );
    process.exitCode = 1;
    return;
  }

  if (password.length < 8) {
    console.error('ADMIN_PASSWORD must be at least 8 characters long.');
    process.exitCode = 1;
    return;
  }

  const db = getDatabase();
  runMigrations(db);

  const existingAdmin = db
    .prepare("SELECT id, username FROM users WHERE role = 'admin' LIMIT 1")
    .get();

  if (existingAdmin) {
    console.error(
      `[create-admin] Refusing bootstrap: an admin user already exists (username="${existingAdmin.username}", id=${existingAdmin.id}). Use POST /api/users with an admin JWT to provision additional staff.`
    );
    process.exitCode = 1;
    return;
  }

  const user = await createUser({
    username,
    fullName,
    email,
    password,
    role: 'admin',
  });

  console.log(`[create-admin] Created admin user "${user.username}" (id=${user.id})`);
}

main()
  .catch((err) => {
    console.error('[create-admin] Failed:', err.message);
    process.exitCode = 1;
  })
  .finally(() => {
    closeDatabase();
  });
