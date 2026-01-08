#!/bin/bash

# =====================================
# MongoDB Backup Scheduler (Cron based)
# =====================================

FREQUENCY="$1"     # example: every 2 hours -> "2h"
BACKUP_DATE="$2"   # example: 12/31/2025  or empty
START_TIME="$3"    # HH:MM
END_TIME="$4"      # HH:MM

CONFIG_FILE="/app/Scripts/backup_window.conf"
MASTER_SCRIPT="/app/Scripts/master_backup_scheduler.sh"

TASK_NAME="mongodb_master_backup"

# --------------- Validation ---------------

if [ -z "$FREQUENCY" ]; then
  echo "ERROR: Frequency required"
  exit 1
fi

# extract number of hours from frequency string (like 1h, 2hr, 3hours)
HOUR_MODIFIER=$(echo "$FREQUENCY" | grep -o '[0-9]\+')

if [ -z "$HOUR_MODIFIER" ] || [ "$HOUR_MODIFIER" -lt 1 ]; then
  HOUR_MODIFIER=1
fi

echo "Creating cron job: Every $HOUR_MODIFIER hour(s)"

# --------------- Write config file ---------------

cat <<EOF > "$CONFIG_FILE"
FREQUENCY=$FREQUENCY
BACKUP_DATE=$BACKUP_DATE
START_TIME=$START_TIME
END_TIME=$END_TIME
EOF

echo "Config file updated: $CONFIG_FILE"

# --------------- Prepare cron expression ---------------

# every N hours in cron format
CRON_EXPR="0 */$HOUR_MODIFIER * * *"

# optional date restriction handled by master script itself

# --------------- Install cron job ---------------

# remove old cron for this task
crontab -l 2>/dev/null | grep -v "$TASK_NAME" > /tmp/mycron || true

# add new one
echo "$CRON_EXPR bash \"$MASTER_SCRIPT\" # $TASK_NAME" >> /tmp/mycron

# load new cron file
crontab /tmp/mycron
rm /tmp/mycron

echo "SUCCESS: Cron created — runs every $HOUR_MODIFIER hour(s)"

exit 0
