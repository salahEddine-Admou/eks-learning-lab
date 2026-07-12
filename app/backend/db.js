const { Pool } = require("pg");

// Connection settings come entirely from environment variables so the SAME
// image runs against local Postgres (docker-compose) or RDS (EKS) with no
// code change — only the env/secret differs.
const pool = new Pool({
  host: process.env.PGHOST || "localhost",
  port: parseInt(process.env.PGPORT || "5432", 10),
  user: process.env.PGUSER || "postgres",
  password: process.env.PGPASSWORD || "postgres",
  database: process.env.PGDATABASE || "appdb",
  // RDS requires SSL. Toggle with PGSSL=true (we don't verify the CA here to
  // keep the tutorial simple; in production you'd pin the RDS CA bundle).
  ssl: process.env.PGSSL === "true" ? { rejectUnauthorized: false } : false,
  max: 5,
  idleTimeoutMillis: 30000,
});

// Create the table on first boot. Retries because the DB may still be starting.
async function initDb(retries = 10) {
  for (let attempt = 1; attempt <= retries; attempt++) {
    try {
      await pool.query(`
        CREATE TABLE IF NOT EXISTS items (
          id   SERIAL PRIMARY KEY,
          name TEXT NOT NULL,
          created_at TIMESTAMPTZ NOT NULL DEFAULT now()
        );
      `);
      console.log("Database ready.");
      return;
    } catch (err) {
      console.error(`DB init attempt ${attempt}/${retries} failed: ${err.message}`);
      if (attempt === retries) throw err;
      await new Promise((r) => setTimeout(r, 3000));
    }
  }
}

module.exports = { pool, initDb };
