const express = require('express');
const cors = require('cors');
const { exec } = require('child_process');
const fs = require('fs');
const path = require('path');

const app = express();
const PORT = 3000;

// =============================
// Linux paths for Docker
// =============================
const CONFIG = {
  linuxPaths: {
    scripts: "/app/Scripts",

    syncScript: "/app/Scripts/mongo-sync.sh",
    schedulerScript: "/app/Scripts/set_backup_schedule.sh",
    restoreScript: "/app/Scripts/restore.sh",

    logFile: "/app/mongodb_dumps/sync_log.txt",
    backupRoot: "/app/mongo_backups"
  }
};

// Keep connection string WITHOUT database name - so it can access all databases
const ATLAS_CONNECTION_STRING =
  "mongodb+srv://gopalakrishnan93843_db_user:Gokulatlas20@cluster0.1x6fmhj.mongodb.net";

// Specify which database(s) you want to sync
// You can make this dynamic based on user input or environment variable
const TARGET_DATABASE = process.env.MONGODB_DATABASE || "gokulDB";

app.use(cors());
app.use(express.json());
app.use(express.static('public'));

// =============================
// Helper: run bash scripts
// =============================
function runBash(scriptPath, args = '') {
  return new Promise((resolve, reject) => {
    const command = `bash "${scriptPath}" ${args}`;

    console.log("Executing:", command);

    exec(
      command,
      {
        maxBuffer: 1024 * 1024 * 20,
      },
      (error, stdout, stderr) => {
        if (error) {
          console.error("Script error:", stderr || error.message);
          return reject(stderr || error.message);
        }
        resolve(stdout || stderr);
      }
    );
  });
}

// =============================
// Validate time window unchanged
// =============================
function validateTimeWindow(startTime, endTime) {
  if (!startTime || !endTime) {
    return {
      valid: false,
      message:
        'Time window is required. Backups are ONLY allowed from 10:00 PM (22:00) to 7:00 AM (07:00).'
    };
  }

  const normalizeTime = (time) => {
    if (!time) return '';
    time = time.replace(/\s+/g, '');

    if (time.toUpperCase().includes('PM') || time.toUpperCase().includes('AM')) {
      const isPM = time.toUpperCase().includes('PM');
      const timeWithoutPeriod = time.replace(/PM|AM/gi, '');
      let [hours, minutes] = timeWithoutPeriod.split(':').map(p => parseInt(p));

      if (isPM && hours !== 12) hours += 12;
      if (!isPM && hours === 12) hours = 0;

      return `${hours.toString().padStart(2, '0')}:${minutes
        .toString()
        .padStart(2, '0')}`;
    }

    return time;
  };

  const start = normalizeTime(startTime);
  const end = normalizeTime(endTime);

  if (start === '22:00' && end === '07:00') {
    return { valid: true };
  }

  return {
    valid: false,
    message:
      'Invalid time window. Backups are ONLY allowed from 10:00 PM (22:00) to 7:00 AM (07:00).'
  };
}

// =============================
// SYNC from Atlas → Local
// =============================
app.post('/api/sync', async (req, res) => {
  try {
    if (!ATLAS_CONNECTION_STRING) {
      return res.status(500).json({
        success: false,
        message: "Atlas connection string missing"
      });
    }

    // Allow user to specify database name, or use default
    const dbName = req.body.database || TARGET_DATABASE;
    console.log("Syncing database:", dbName);

    // Pass both connection string AND database name to the script
    const args = `"${ATLAS_CONNECTION_STRING}" "${dbName}"`;

    const output = await runBash(
      CONFIG.linuxPaths.syncScript,
      args
    );

    res.json({
      success: true,
      message: "Sync completed successfully",
      database: dbName,
      output
    });
  } catch (err) {
    res.status(500).json({
      success: false,
      message: "Sync failed",
      error: err
    });
  }
});

// =============================
// Schedule backups (cron based)
// =============================
app.post('/api/schedule', async (req, res) => {
  try {
    const { frequency, backup_date, start_time, end_time } = req.body;

    if (!frequency) {
      return res.status(400).json({
        success: false,
        message: "Frequency is required"
      });
    }

    const validation = validateTimeWindow(start_time, end_time);
    if (!validation.valid) {
      return res.status(400).json({
        success: false,
        message: validation.message
      });
    }

    const args = `"${frequency}" "${backup_date || ''}" "${start_time}" "${end_time}"`;

    const output = await runBash(
      CONFIG.linuxPaths.schedulerScript,
      args
    );

    res.json({
      success: true,
      message: "Schedule applied successfully using cron",
      output
    });
  } catch (err) {
    res.status(500).json({
      success: false,
      message: "Schedule failed",
      error: err
    });
  }
});

// =============================
// Restore specific backup ZIP
// =============================
app.post('/api/restore', async (req, res) => {
  try {
    const { backupPath, database } = req.body;

    if (!backupPath) {
      return res.status(400).json({
        success: false,
        message: "Backup path required"
      });
    }

    // Allow user to specify target database, or use default
    const dbName = database || TARGET_DATABASE;
    console.log("Restoring to database:", dbName);

    const args = `"${backupPath}" "${dbName}"`;

    const output = await runBash(
      CONFIG.linuxPaths.restoreScript,
      args
    );

    res.json({
      success: true,
      message: "Restore completed",
      database: dbName,
      output
    });

  } catch (err) {
    res.status(500).json({
      success: false,
      message: "Restore failed",
      error: err
    });
  }
});

// =============================
// Search backups folder
// =============================
app.post('/api/backups/search', (req, res) => {
  try {
    const { startDate, endDate, startTime, endTime } = req.body;
    const backupRoot = CONFIG.linuxPaths.backupRoot;

    if (!fs.existsSync(backupRoot)) {
      return res.json({ backups: [] });
    }

    // Convert various date formats → YYYY-MM-DD
    function normalizeDate(d) {
      if (!d) return null;
      
      // Handle YYYY-MM-DD format (ISO standard, HTML date input default)
      if (/^\d{4}-\d{2}-\d{2}$/.test(d)) {
        return d;
      }
      
      // Handle DD-MM-YYYY format
      if (/^\d{2}-\d{2}-\d{4}$/.test(d)) {
        const [dd, mm, yyyy] = d.split("-");
        return `${yyyy}-${mm}-${dd}`;
      }
      
      // Invalid format
      return null;
    }

    const normStart = normalizeDate(startDate);
    const normEnd = normalizeDate(endDate);

    // Validate date formats
    if (startDate && !normStart) {
      return res.status(400).json({
        backups: [],
        error: `Invalid start date format: ${startDate}. Expected YYYY-MM-DD or DD-MM-YYYY`
      });
    }

    if (endDate && !normEnd) {
      return res.status(400).json({
        backups: [],
        error: `Invalid end date format: ${endDate}. Expected YYYY-MM-DD or DD-MM-YYYY`
      });
    }

    function collect(dir) {
      let results = [];
      const entries = fs.readdirSync(dir, { withFileTypes: true });

      for (const entry of entries) {
        const full = path.join(dir, entry.name);

        if (entry.isDirectory()) {
          results = results.concat(collect(full));
          continue;
        }

        if (!entry.name.endsWith(".zip")) continue;

        // folder date (YYYY-MM-DD)
        const parts = full.split(path.sep);
        const dateFolder = parts[parts.length - 2];

        // filter date range
        if (normStart && dateFolder < normStart) continue;
        if (normEnd && dateFolder > normEnd) continue;

        // extract HH:MM:SS
        let time = "00:00:00";
        const t = entry.name.match(/backup_(\d{2}-\d{2}-\d{2})/);

        if (t) {
          time = t[1].replace(/-/g, ":");
        }

        // time filters
        if (startTime && time < startTime) continue;
        if (endTime && time > endTime) continue;

        const stats = fs.statSync(full);

        results.push({
          name: entry.name,
          date: dateFolder,
          time,
          sizeKB: (stats.size / 1024).toFixed(2),
          path: full
        });
      }

      return results;
    }

    const backups = collect(backupRoot);

    res.json({ backups });

  } catch (err) {
    console.error("SEARCH ERROR", err);
    res.status(500).json({
      backups: [],
      error: err.message
    });
  }
});


// =============================
app.get('/api/status', (req, res) => {
  res.json({
    status: 'OK',
    database: TARGET_DATABASE,
    backupFolder: CONFIG.linuxPaths.backupRoot,
    scriptsFolder: CONFIG.linuxPaths.scripts,
    lastUpdated: new Date().toISOString()
  });
});

app.get('/api/health', (req, res) => {
  res.json({
    status: 'healthy',
    os: 'linux',
    timestamp: new Date().toISOString()
  });
});

app.listen(PORT, "0.0.0.0", () => {
  console.log('===========================================');
  console.log(' MongoDB Backup Management System (Linux) ');
  console.log('===========================================');
  console.log(` Server: http://localhost:${PORT}`);
  console.log(` Default Database: ${TARGET_DATABASE}`);
  console.log('===========================================');
});