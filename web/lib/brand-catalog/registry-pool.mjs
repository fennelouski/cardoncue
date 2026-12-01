import pg from 'pg';

export function createCanonicalRegistryPool() {
  const connectionString = process.env.POSTGRES_URL;
  if (!connectionString) throw new Error('The existing CardOnCue registry connection is not configured');
  return new pg.Pool({ connectionString, connectionTimeoutMillis: 8000, max: 2 });
}

let runtimePool;
export function getCanonicalRegistryPool() {
  return runtimePool ??= createCanonicalRegistryPool();
}
