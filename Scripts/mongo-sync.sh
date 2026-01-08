#!/bin/bash
# ================================
# MongoDB Sync Script (Bash)
# ================================
set -e

# ---------- PARAMETERS ----------
ATLAS_CONNECTION_STRING="$1"
DATABASE_NAME="$2"

if [ -z "$ATLAS_CONNECTION_STRING" ]; then
  echo "ERROR: ATLAS_CONNECTION_STRING is required"
  exit 1
fi

# Use provided database name or default to gokulDB
if [ -z "$DATABASE_NAME" ]; then
  DATABASE_NAME="gokulDB"
fi

# FIXED: Use host.docker.internal to access Windows MongoDB from Docker
LOCAL_HOST="host.docker.internal"
LOCAL_PORT="27017"

DUMP_DIR="/app/mongodb_dumps"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_DIR="$DUMP_DIR/backup_$TIMESTAMP"

LOG_FILE="$DUMP_DIR/sync_log.txt"

# ---------- Ensure directories exist ----------
mkdir -p "$DUMP_DIR"
mkdir -p "$BACKUP_DIR"

# ---------- LOG FUNCTION ----------
write_log () {
  message="$(date +"%Y-%m-%d %H:%M:%S") - $1"
  echo "$message"
  echo "$message" >> "$LOG_FILE"
}

write_log "=== Starting MongoDB Sync from Atlas ==="
write_log "Source: MongoDB Atlas"
write_log "Target: $LOCAL_HOST:$LOCAL_PORT"
write_log "Database: $DATABASE_NAME"

# ---------- Step 1: Test Atlas connection ----------
write_log "Testing connection to Atlas..."

if command -v mongosh >/dev/null 2>&1; then
  if mongosh "$ATLAS_CONNECTION_STRING" --quiet --eval 'db.runCommand({ping:1})' >/dev/null 2>&1; then
    write_log "Atlas connection OK"
  else
    write_log "Atlas ping failed (continuing anyway)"
  fi
else
  write_log "mongosh not installed — skipping connection test"
fi

# ---------- Step 2: Dump from Atlas ----------
write_log "Taking dump from Atlas..."

if mongodump --uri="$ATLAS_CONNECTION_STRING" --db="$DATABASE_NAME" --out="$BACKUP_DIR"; then
  write_log "Dump completed successfully"

  DB_PATH="$BACKUP_DIR/$DATABASE_NAME"

  if ls "$DB_PATH"/*.bson >/dev/null 2>&1; then
    COUNT=$(ls "$DB_PATH"/*.bson | wc -l)
    write_log "Collections dumped: $COUNT"

    SIZE=$(du -sh "$DB_PATH" | awk '{print $1}')
    write_log "Dump size: $SIZE"
  else
    write_log "WARNING: No BSON files found"
  fi
else
  write_log "ERROR: mongodump failed"
  exit 1
fi

# ---------- Step 3: Restore locally ----------
write_log "Restoring to local MongoDB..."

DB_PATH="$BACKUP_DIR/$DATABASE_NAME"

if mongorestore --host="$LOCAL_HOST" --port="$LOCAL_PORT" --db="$DATABASE_NAME" --drop "$DB_PATH"; then
  write_log "Restore completed successfully"
else
  write_log "ERROR: Restore failed"
  exit 1
fi

# ---------- Step 4: Verify restore ----------
write_log "Verifying restored data..."

if command -v mongosh >/dev/null 2>&1; then
  LOCAL_URI="mongodb://$LOCAL_HOST:$LOCAL_PORT/$DATABASE_NAME"
  mongosh "$LOCAL_URI" --quiet --eval 'db.getCollectionNames()' >/dev/null 2>&1 && \
  write_log "Verification finished"
else
  write_log "mongosh not installed — skipping verification"
fi

# ---------- Step 5: Cleanup old backups ----------
write_log "Cleaning old backups (keeping last 5)…"

ls -dt $DUMP_DIR/backup_* 2>/dev/null | tail -n +6 | xargs -r rm -rf

write_log "=== Sync completed successfully ==="
write_log ""

exit 0