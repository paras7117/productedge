import { getDb, runMigrations, seedCoreCatalog } from './db.ts';

const db = getDb();
runMigrations(db);
seedCoreCatalog(db);
console.log('Database migrations and core catalog setup completed successfully.');
