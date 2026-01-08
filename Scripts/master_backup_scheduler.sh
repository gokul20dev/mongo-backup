#!/bin/bash

# ===============================
# Backup Window Controller (Bash)
# ===============================

CONFIG_FILE="/app/Scripts/backup_window.conf"
BACKUP_SCRIPT="/app/Scripts/mongo-backup.sh"

# ---------- Load Config File ----------
if [ -f "$CONFIG_FILE" ]; then
  while IFS='=' read -r key value; do
    # skip empty lines and comments
    [[ -z "$key" || "$key" =~ ^# ]] && continue

    key=$(echo "$key" | xargs)
    value=$(echo "$value" | xargs)

    export "$key"="$value"
  done < "$CONFIG_FILE"
fi

CUR_DATE=$(date +"%Y-%m-%d")
CUR_TIME=$(date +"%H:%M")

# ---------- Check scheduled date ----------
if [[ -n "$BACKUP_DATE" && "$BACKUP_DATE" != "$CUR_DATE" ]]; then
  echo "Skipped - not scheduled date"
  exit 0
fi

# ---------- Check time window ----------
if [[ -n "$START_TIME" && -n "$END_TIME" ]]; then

  IN_WINDOW=false

  # Case: window crosses midnight (22:00 -> 07:00)
  if [[ "$START_TIME" > "$END_TIME" ]]; then
    if [[ "$CUR_TIME" > "$START_TIME" || "$CUR_TIME" < "$END_TIME" ]]; then
      IN_WINDOW=true
    fi
  else
    # Normal window (e.g., 10:00 -> 18:00)
    if [[ "$CUR_TIME" > "$START_TIME" && "$CUR_TIME" < "$END_TIME" ]]; then
      IN_WINDOW=true
    fi
  fi

  if [[ "$IN_WINDOW" = false ]]; then
    echo "Skipped - outside time window ($START_TIME to $END_TIME). Current time: $CUR_TIME"
    exit 0
  fi
fi

echo "Running backup at $(date)"

# ---------- Execute backup script ----------
bash "$BACKUP_SCRIPT"
