#!/bin/bash -eu

# Sync light shows from the LIGHTSHOW_SHARE_NAME share into the LightShow
# folder of the lightshow drive, the same way copy-music.sh syncs music.
# Shows (.fseq plus matching .mp3/.wav) can sit at the top of the share or
# in a "LightShow" folder on the share; either way they end up in
# LightShow/ on the drive, which is where the car looks for them.

SRC="/mnt/lightshowarchive"
DST_DRIVE="/mnt/lightshow"
DST="$DST_DRIVE/LightShow"
LOG="/tmp/rsynclightshowlog.txt"

# check that DST_DRIVE is the mounted disk image, not the mountpoint directory
if ! findmnt --mountpoint "$DST_DRIVE" > /dev/null
then
  log "$DST_DRIVE not mounted, skipping light show sync"
  exit
fi

function connectionmonitor {
  while true
  do
    for _ in {1..10}
    do
      if timeout 3 /root/bin/archive-is-reachable.sh "$ARCHIVE_SERVER"
      then
        # sleep and then continue outer loop
        sleep 5
        continue 2
      fi
      sleep 1
    done
    log "connection dead, killing copy-lightshow"
    # Give rsync a chance to clean up before killing it hard.
    killall rsync || true
    sleep 2
    killall -9 rsync || true
    kill -9 "$1" || true
    return
  done
}

function do_lightshow_sync {
  log "Syncing light shows from archive..."

  # return immediately if the archive mount can't be accessed
  if ! timeout 5 stat "$SRC" > /dev/null
  then
    log "Error: $SRC is not accessible"
    return
  fi

  # check that SRC is the mounted cifs archive and not the empty mountpoint
  # directory, since the latter would cause all shows to be deleted from DST
  if ! findmnt --mountpoint "$SRC" > /dev/null
  then
    log "Error: $SRC not mounted"
    return
  fi

  local from="$SRC"
  if [ -d "$SRC/LightShow" ]
  then
    from="$SRC/LightShow"
  fi

  mkdir -p "$DST"

  connectionmonitor $$ &

  if ! rsync -rum --no-human-readable --exclude=.fseventsd/*** --exclude=*.DS_Store --exclude=.metadata_never_index \
                --exclude="System Volume Information/***" \
                --delete --modify-window=2 --info=stats2 "$from/" "$DST" &> "$LOG"
  then
    log "rsync failed with error $?"
  fi

  # Stop the connection monitor.
  kill %1 || true

  # parse log for relevant info
  declare -i NUM_FILES_COPIED
  NUM_FILES_COPIED=$(($(sed -n -e 's/\(^Number of regular files transferred: \)\([[:digit:]]\+\).*/\2/p' "$LOG")))
  declare -i NUM_FILES_DELETED
  NUM_FILES_DELETED=$(($(sed -n -e 's/\(^Number of deleted files: [[:digit:]]\+ (reg: \)\([[:digit:]]\+\)*.*/\2/p' "$LOG")))
  declare -i NUM_FILES_ERROR
  NUM_FILES_ERROR=$(($(grep -c "failed to open" $LOG || true)))

  NUM_FILES_COPIED=$((NUM_FILES_COPIED-NUM_FILES_ERROR))

  local message="Copied $NUM_FILES_COPIED light show file(s), deleted $NUM_FILES_DELETED, and encountered $NUM_FILES_ERROR errors."

  if [ $NUM_FILES_COPIED -ne 0 ] || [ $NUM_FILES_DELETED -ne 0 ] || [ $NUM_FILES_ERROR -ne 0 ]
  then
    /root/bin/send-push-message "$NOTIFICATION_TITLE:" "$message"
  else
    log "$message"
  fi
}

if ! do_lightshow_sync
then
  log "Error while syncing light shows"
fi
