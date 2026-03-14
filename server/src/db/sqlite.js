import initSqlJs from 'sql.js';
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';
import { dirname } from 'path';

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const dataDir = path.join(__dirname, '../../data');

// Ensure data directory exists
if (!fs.existsSync(dataDir)) {
  fs.mkdirSync(dataDir, { recursive: true });
}

const dbPath = path.join(dataDir, 'server.db');

let db = null;
let SQL = null;

// Initialize SQL.js
export async function initDatabase() {
  SQL = await initSqlJs();

  // Load existing database or create new one
  if (fs.existsSync(dbPath)) {
    const buffer = fs.readFileSync(dbPath);
    db = new SQL.Database(buffer);
  } else {
    db = new SQL.Database();
    createTables();
    saveDatabase();
  }

  return db;
}

function createTables() {
  db.run(`
    CREATE TABLE IF NOT EXISTS devices (
      id TEXT PRIMARY KEY,
      name TEXT,
      device_code TEXT UNIQUE NOT NULL,
      device_token TEXT UNIQUE NOT NULL,
      last_heartbeat DATETIME,
      status TEXT DEFAULT 'offline',
      created_at DATETIME DEFAULT CURRENT_TIMESTAMP
    )
  `);

  // Create indexes
  try {
    db.run('CREATE INDEX IF NOT EXISTS idx_device_code ON devices(device_code)');
    db.run('CREATE INDEX IF NOT EXISTS idx_device_token ON devices(device_token)');
  } catch (e) {
    // Index may already exist
  }
}

function saveDatabase() {
  const data = db.export();
  const buffer = Buffer.from(data);
  fs.writeFileSync(dbPath, buffer);
}

// Query helpers - return the actual result directly
function queryOne(sql, params = []) {
  const stmt = db.prepare(sql);
  stmt.bind(params);
  const result = stmt.step();
  const row = result ? stmt.getAsObject() : null;
  stmt.free();
  return row;
}

function queryAll(sql, params = []) {
  const stmt = db.prepare(sql);
  stmt.bind(params);
  const results = [];
  while (stmt.step()) {
    results.push(stmt.getAsObject());
  }
  stmt.free();
  return results;
}

function run(sql, params = []) {
  db.run(sql, params);
  saveDatabase();
}

// Export a simple API that matches better-sqlite3 style
export const deviceQueries = {
  create: {
    run: (id, name, code, token) => {
      run(`
        INSERT INTO devices (id, name, device_code, device_token, last_heartbeat, status)
        VALUES (?, ?, ?, ?, datetime('now'), 'offline')
      `, [id, name, code, token]);
    }
  },

  findByCode: {
    get: (code) => queryOne('SELECT * FROM devices WHERE device_code = ?', [code])
  },

  findByToken: {
    get: (token) => queryOne('SELECT * FROM devices WHERE device_token = ?', [token])
  },

  updateStatus: {
    run: (status, id) => {
      run(`UPDATE devices SET status = ?, last_heartbeat = datetime('now') WHERE id = ?`, [status, id]);
    }
  },

  updateHeartbeat: {
    run: (status, id) => {
      run(`UPDATE devices SET last_heartbeat = datetime('now'), status = ? WHERE id = ?`, [status, id]);
    }
  },

  updateName: {
    run: (name, id) => {
      run(`UPDATE devices SET name = ? WHERE id = ?`, [name, id]);
    }
  },

  getOnlineDevices: {
    all: () => queryAll(`
      SELECT id, name, status, last_heartbeat
      FROM devices
      WHERE status = 'online'
      ORDER BY name
    `)
  },

  getAllDevices: {
    all: () => queryAll(`
      SELECT id, name, device_code, device_token, status, last_heartbeat
      FROM devices
      ORDER BY name
    `)
  },

  getById: {
    get: (id) => queryOne('SELECT id, name, status, last_heartbeat FROM devices WHERE id = ?', [id])
  },

  // Get devices that should be marked as offline (returns their IDs)
  getTimedOutDevices: {
    all: (timeoutSeconds) => queryAll(`
      SELECT id FROM devices
      WHERE status = 'online'
        AND datetime(last_heartbeat, '+${timeoutSeconds} seconds') < datetime('now')
    `, [])
  },

  // Mark devices as offline if they haven't sent heartbeat within timeout seconds
  markOfflineDevices: {
    run: (timeoutSeconds) => {
      run(`
        UPDATE devices
        SET status = 'offline'
        WHERE status = 'online'
          AND datetime(last_heartbeat, '+${timeoutSeconds} seconds') < datetime('now')
      `, []);
    }
  },

  // Get count of online devices
  getOnlineCount: {
    get: () => queryOne('SELECT COUNT(*) as count FROM devices WHERE status = "online"')
  },
};

// Auto-initialize
initDatabase().catch(err => {
  console.error('Failed to initialize database:', err);
});

export default db;
