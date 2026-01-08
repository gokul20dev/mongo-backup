#!/bin/bash

# ==============================================
# Restore a specific MongoDB backup ZIP file
# ==============================================

# ---------- Arguments ----------
BACKUP_ZIP_PATH="$1"
DATABASE_NAME="$2"

if [ -z "$BACKUP_ZIP_PATH" ]; then
  echo "ERROR: Backup ZIP file path required"
  exit 1
fi

if [ -z "$DATABASE_NAME" ]; then
  echo "ERROR: Database name required as second argument"
  exit 1
fi

# ---------- Configuration ----------
LOCAL_HOST="host.docker.internal"
LOCAL_PORT="27017"

TEMP_EXTRACT_DIR="/app/mongodb_dumps/temp_restore"
LOG_DIR="/app/mongo_backups"
LOG_FILE="${LOG_DIR}/restore.log"

# Create log directory if it doesn't exist
mkdir -p "$LOG_DIR"

# ---------- Tools ----------
MONGORESTORE_BIN="mongorestore"
MONGOSH_BIN="mongosh"

# ---------- Logging ----------
write_log () {
  msg="$(date '+%Y-%m-%d %H:%M:%S') - $1"
  echo "$msg"
  echo "$msg" >> "$LOG_FILE"
}

write_log "=== Starting Backup Restore ==="
write_log "Backup file: $BACKUP_ZIP_PATH"
write_log "Target: $LOCAL_HOST:$LOCAL_PORT"
write_log "Database: $DATABASE_NAME"

# ---------- Step 1: Validate file ----------
if [ ! -f "$BACKUP_ZIP_PATH" ]; then
  write_log "ERROR: Backup file not found: $BACKUP_ZIP_PATH"
  exit 1
fi

FILE_SIZE=$(du -h "$BACKUP_ZIP_PATH" | awk '{print $1}')
write_log "Backup file found ($FILE_SIZE)"

# ---------- Step 2: Reset temp dir ----------
rm -rf "$TEMP_EXTRACT_DIR"
mkdir -p "$TEMP_EXTRACT_DIR"

# ---------- Step 3: Extract ZIP (handle Windows backslashes) ----------
write_log "Extracting backup archive..."

# Use -qq to suppress warnings about backslashes, -o to overwrite without prompting
if unzip -qq -o "$BACKUP_ZIP_PATH" -d "$TEMP_EXTRACT_DIR" 2>&1 | tee -a "$LOG_FILE"; then
  write_log "Extraction completed"
else
  EXTRACT_EXIT_CODE=${PIPESTATUS[0]}
  if [ $EXTRACT_EXIT_CODE -eq 1 ]; then
    # Exit code 1 often means warnings (like backslash warnings) but extraction succeeded
    write_log "Extraction completed with warnings (likely Windows path format)"
  else
    write_log "ERROR: Failed to extract backup (exit code: $EXTRACT_EXIT_CODE)"
    exit 1
  fi
fi

# ---------- Step 4: Find BSON folder ----------
write_log "Locating database files..."

# List what was extracted
write_log "Contents of extraction directory:"
find "$TEMP_EXTRACT_DIR" -type f -name "*.bson" >> "$LOG_FILE" 2>&1

DB_FOLDER=""

# Search for any folder containing .bson files
DB_FOLDER=$(find "$TEMP_EXTRACT_DIR" -type f -name "*.bson" -print0 | head -z -n 1 | xargs -0 dirname 2>/dev/null)

if [ -z "$DB_FOLDER" ]; then
  write_log "ERROR: Could not find BSON files in backup"
  write_log "Full directory listing:"
  ls -laR "$TEMP_EXTRACT_DIR" >> "$LOG_FILE" 2>&1
  exit 1
fi

write_log "Found database folder: $DB_FOLDER"

# ---------- Step 5: List collections ----------
collections=$(find "$DB_FOLDER" -name "*.bson" -exec basename {} \; | sed 's/.bson$//' | tr '\n' ' ')

write_log "Collections to restore: $collections"

# ---------- Step 6: Restore ----------
write_log "Restoring database..."

RESTORE_OUTPUT=$($MONGORESTORE_BIN \
  --host="$LOCAL_HOST" \
  --port="$LOCAL_PORT" \
  --db="$DATABASE_NAME" \
  --drop \
  "$DB_FOLDER" 2>&1)

RESTORE_EXIT_CODE=$?

echo "$RESTORE_OUTPUT" >> "$LOG_FILE"

if [ $RESTORE_EXIT_CODE -eq 0 ]; then
  write_log "Restore completed successfully"
else
  write_log "ERROR: Restore failed (exit code: $RESTORE_EXIT_CODE)"
  write_log "Output: $RESTORE_OUTPUT"
  exit 1
fi

# ---------- Step 7: Verify ----------
write_log "Verifying restored data..."

if command -v "$MONGOSH_BIN" >/dev/null 2>&1; then
  URI="mongodb://$LOCAL_HOST:$LOCAL_PORT/$DATABASE_NAME"
  COLLECTION_COUNT=$($MONGOSH_BIN "$URI" --quiet --eval "db.getCollectionNames().length" 2>/dev/null)
  write_log "Verification: Found $COLLECTION_COUNT collections in database '$DATABASE_NAME'"
  
  # List the collections
  COLLECTION_LIST=$($MONGOSH_BIN "$URI" --quiet --eval "db.getCollectionNames().join(', ')" 2>/dev/null)
  write_log "Collections: $COLLECTION_LIST"
else
  write_log "mongosh not installed, skipped verification"
fi

# ---------- Step 8: Cleanup ----------
write_log "Cleaning up temp files..."
rm -rf "$TEMP_EXTRACT_DIR"

write_log "=== Restore completed successfully ==="
echo "SUCCESS: Backup restored to local MongoDB database '$DATABASE_NAME'"

exit 0