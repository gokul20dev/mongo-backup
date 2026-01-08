#!/bin/bash

# ============================
# MongoDB ATLAS BACKUP SCRIPT
# ============================

# Atlas connection string from environment variable
ATLAS_CONNECTION_STRING="${ATLAS_URI:-mongodb+srv://gopalakrishnan93843_db_user:Gokulatlas20@cluster0.1x6fmhj.mongodb.net}"

# Database name
DB_NAME="${1:-${MONGODB_DATABASE:-gokulDB}}"

BACKUP_ROOT="/app/mongo_backups"
LOG_FILE="/app/mongo_backups/backup.log"
MONGODUMP_BIN="mongodump"

# ---------- Date / Time ----------
DATE=$(date +"%Y-%m-%d")
TIME=$(date +"%H-%M-%S")

DATE_FOLDER="$BACKUP_ROOT/$DATE"
BACKUP_FOLDER="$DATE_FOLDER/$TIME"

mkdir -p "$BACKUP_FOLDER"

echo "[$(date)] Starting Atlas backup for database: $DB_NAME" | tee -a "$LOG_FILE"

# ---------- Dump from Atlas ----------
if $MONGODUMP_BIN --uri="$ATLAS_CONNECTION_STRING" --db="$DB_NAME" --out="$BACKUP_FOLDER"; then
  echo "[$(date)] Dump from Atlas completed" | tee -a "$LOG_FILE"
  
  # Count collections
  if ls "$BACKUP_FOLDER/$DB_NAME"/*.bson >/dev/null 2>&1; then
    COUNT=$(ls "$BACKUP_FOLDER/$DB_NAME"/*.bson | wc -l)
    echo "[$(date)] Collections backed up: $COUNT" | tee -a "$LOG_FILE"
  fi
else
  echo "[$(date)] ERROR: Atlas dump failed" | tee -a "$LOG_FILE"
  exit 1
fi

# ---------- Zip backup ----------
ZIP_FILE="$DATE_FOLDER/backup_$TIME.zip"
cd "$DATE_FOLDER" || exit 1

if zip -r "backup_$TIME.zip" "$TIME" >/dev/null 2>&1; then
  echo "[$(date)] Backup archived: $ZIP_FILE" | tee -a "$LOG_FILE"
  
  # Get file size
  SIZE=$(du -h "$ZIP_FILE" | awk '{print $1}')
  echo "[$(date)] Backup size: $SIZE" | tee -a "$LOG_FILE"
else
  echo "[$(date)] ERROR: Failed to create ZIP" | tee -a "$LOG_FILE"
  exit 1
fi

# ---------- Cleanup extracted folder ----------
rm -rf "$BACKUP_FOLDER"

# ---------- Cleanup old backups (keep last 10) ----------
echo "[$(date)] Cleaning old backups..." | tee -a "$LOG_FILE"
ls -dt $BACKUP_ROOT/*/backup_*.zip 2>/dev/null | tail -n +11 | xargs -r rm -f

echo "[$(date)] Atlas backup completed successfully for database: $DB_NAME" | tee -a "$LOG_FILE"