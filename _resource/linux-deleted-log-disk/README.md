# Deleted log, full disk

Example code for the article
[Why Deleting a Big Log Doesn't Free Disk Space](https://devopsvn.tech/linux-deleted-log-disk-space/).
Tested on Docker 27.4 with `debian:12-slim` (Debian 12.15, lsof 4.95.0, logrotate 3.21.0).

| File | Purpose |
| --- | --- |
| `start-lab.sh` | Starts a throwaway container `disk-lab` with a 200 MB tmpfs at `/data`, installs `lsof` and `logrotate`, and copies the files below in. |
| `app.sh` | A small "application" that keeps `/data/app.log` open on fd 1 and writes a line every second. It reopens the log on `SIGHUP`. `FILLER=50M` changes the starting size, `APPEND=0` opens the log without `O_APPEND`. |
| `logrotate-create.conf` | `create` rotation with no reopen: the trap. |
| `logrotate-postrotate.conf` | `create` rotation plus a `postrotate` `SIGHUP`: the fix. |
| `logrotate-copytruncate.conf` | `copytruncate` rotation, for apps that can't reopen their log. |
| `stop-lab.sh` | Removes the container. |

```sh
./start-lab.sh
docker exec -d disk-lab /usr/local/bin/app.sh
docker exec -it disk-lab bash

# inside the container
rm /data/app.log
df -h /data          # still 151M used
du -sh /data         # 0
lsof +L1             # app.sh holds /data/app.log (deleted)
ls -l /proc/$(pgrep -x app.sh)/fd
: > /proc/$(pgrep -x app.sh)/fd/1
df -h /data          # 0 used

exit
./stop-lab.sh
```
