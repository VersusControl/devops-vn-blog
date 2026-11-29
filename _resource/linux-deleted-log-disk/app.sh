#!/bin/sh
# A tiny "application" that keeps its log open, like most real services.
# It opens /data/app.log once (fd 1, append mode) and writes a line every second.
# On SIGHUP it reopens the log, which is what nginx and many daemons do.
LOG=/data/app.log

# APPEND=0 opens the log without O_APPEND (like some apps do), to show the
# copytruncate pitfall. The default is append mode, which is what you want.
reopen() {
  if [ "${APPEND:-1}" = 1 ]; then exec >>"$LOG"; else exec 1<>"$LOG"; fi
}
trap reopen HUP

reopen
# Old log lines, so the file is big enough to matter (150 MB unless FILLER is set).
yes "2026-11-29T10:00:00Z INFO request served in 12 ms" | head -c "${FILLER:-150M}"
while true; do
  date -u +"%Y-%m-%dT%H:%M:%SZ INFO still running"
  sleep 1
done
