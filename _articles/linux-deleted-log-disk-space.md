---
layout: post
title: "Why Deleting a Big Log Doesn't Free Disk Space"
subtitle: "Why df and du disagree after you delete a log, how to find the process holding it and free the space without a restart, and which logrotate setting stops it from happening again."
date: 2026-11-29
author: Quan Huynh
tags: [linux, disk, logrotate, troubleshooting, sre]
image: /assets/images/posts/linux-deleted-log-disk-space/cover.svg
---

A disk alert fires on a server: `/var` is 95% full. You find a 20 GB application log, delete it,
and run `df` again. The disk is still 95% full. Then you run `du` to see what is using the space,
and it reports almost nothing. Two standard tools now disagree by 20 GB.

Both tools are right. The file you deleted still exists, because a running process still has it
open. Linux keeps its data on disk until that process closes it, and no directory listing shows it
anymore.

This post explains why that happens, then walks through the full fix on a small lab: confirm the
problem, find the process, get the space back without restarting the application, and configure
`logrotate` so the same thing doesn't happen next week. After that, a `df`/`du` mismatch takes a
few minutes to diagnose, and you can tell which rotation setting each of your services needs.

> **Code for this post:** [_resource/linux-deleted-log-disk](https://github.com/VersusControl/devops-vn-blog/tree/main/_resource/linux-deleted-log-disk).
> I ran every command in a `debian:12-slim` container on Docker 27.4 (Debian 12.15, lsof 4.95.0,
> logrotate 3.21.0), on a 200 MB tmpfs mounted at `/data`. The outputs below come from that run.

## A File Is a Name and an Inode

On Linux, a file has two parts:

- The *inode* holds the file's data blocks and metadata: size, owner, permissions, and a *link
  count*, which is the number of names pointing at it.
- A *directory entry* is a name, such as `/data/app.log`, that points at the inode.

`rm` doesn't erase data. It calls the `unlink()` system call, which removes one name and lowers the
link count by one. The [unlink(2) man page](https://man7.org/linux/man-pages/man2/unlink.2.html)
states the rule: if the name was the last link but a process still has the file open, the file
stays until the last file descriptor referring to it is closed.

A *file descriptor* is the number a process gets when it opens a file. A service that writes a log
usually opens the file once at startup and keeps that descriptor for its whole life. Deleting the
name doesn't touch the descriptor, so the service keeps writing into a file nobody can see.

This also explains why the two tools disagree:

- `du` walks the directory tree and adds up the size of every file it finds by name. The deleted
  file has no name, so `du` skips it.
- `df` asks the filesystem how many blocks are in use. The blocks are still allocated, so `df`
  counts them.

![The app.sh process, PID 3568, holds fd 1 open on the app.log inode: 150 MB of blocks with links 0. The directory entry /data/app.log that pointed at it was removed by rm. du walks names and finds 0, while df counts used blocks and finds 151M.](/assets/images/posts/linux-deleted-log-disk-space/deleted-open-file.svg)

## Set Up the Lab

The lab is a container with a small tmpfs disk and a stand-in for a real service. `app.sh` opens
`/data/app.log` once, writes 150 MB of old log lines into it, and then appends a line every second,
the way most daemons keep a log open:

```sh
reopen() {
  if [ "${APPEND:-1}" = 1 ]; then exec >>"$LOG"; else exec 1<>"$LOG"; fi
}
trap reopen HUP

reopen
yes "2026-11-29T10:00:00Z INFO request served in 12 ms" | head -c "${FILLER:-150M}"
while true; do
  date -u +"%Y-%m-%dT%H:%M:%SZ INFO still running"
  sleep 1
done
```

`exec >>"$LOG"` points the script's standard output (file descriptor 1) at the log in append mode.
The `trap` makes the script reopen the log when it receives `SIGHUP`. Many daemons reopen their logs
on `SIGHUP`; others use a different signal (nginx uses `SIGUSR1`, which is what `nginx -s reopen`
sends). The `APPEND` and `FILLER` variables are used later, in the `copytruncate` section.

Start the lab and the application:

```sh
cd _resource/linux-deleted-log-disk
./start-lab.sh
docker exec -d disk-lab /usr/local/bin/app.sh
docker exec -it disk-lab bash
```

`start-lab.sh` mounts the tmpfs with `mode=755` and makes the config files owned by root. Both
matter: logrotate refuses to rotate in a world-writable directory, and it ignores config files that
root doesn't own.

## Step 1: Confirm the Space Is Held by a Deleted File

Delete the log, then compare the two tools:

```sh
rm /data/app.log
df -h /data
du -sh /data
```

```text
Filesystem      Size  Used Avail Use% Mounted on
tmpfs           200M  151M   50M  76% /data
0	/data
```

`df` still reports 151M used, and `du` finds 0. That gap is the signal. When `df` is much higher
than `du` on the same mount, look for a deleted file that is still open before you look for
anything else.

(A small gap between the two is normal on a real filesystem; a gap the size of a big log is not.
Also, don't confuse this with the ext4 root reserve. ext4 keeps about 5% of blocks for root, which
makes `Used` plus `Avail` add up to less than `Size`. It doesn't make `du` report too little.)

## Step 2: Find the Process That Holds It

`lsof` lists open files. The `+L1` option selects open files whose link count is less than 1, that
is, open files with no name left:

```sh
lsof +L1
```

```text
COMMAND  PID USER   FD   TYPE DEVICE  SIZE/OFF NLINK NODE NAME
app.sh  3568 root    1w   REG  0,546 157286760     0    2 /data/app.log (deleted)
sleep   3602 root    1w   REG  0,546 157286760     0    2 /data/app.log (deleted)
```

Read the columns from left to right:

- `COMMAND` and `PID`: the process. Here it is `app.sh`, PID 3568.
- `FD`: `1w` means file descriptor 1, open for writing. That's standard output, which the script
  sent to the log.
- `SIZE/OFF`: 157286760 bytes, the 150 MB that `du` can't see.
- `NLINK` is 0, and `NAME` ends with `(deleted)`.

The second line, `sleep`, is not noise. A child process inherits its parent's open file
descriptors, so the `sleep 1` that `app.sh` runs holds the same file. Worker processes on a real
server do the same. If you restart only the parent while a child still has the file open, the space
stays allocated.

`lsof` isn't installed on every server or container image. The same information is in `/proc`,
which the kernel provides on every Linux system. Each process has a directory `/proc/<pid>/fd` with
one symbolic link per open descriptor
([proc_pid_fd(5)](https://man7.org/linux/man-pages/man5/proc_pid_fd.5.html)):

```sh
ls -l /proc/3568/fd
```

```text
lr-x------ 1 root root 64 Nov 29 15:44 0 -> /dev/null
l-wx------ 1 root root 64 Nov 29 15:44 1 -> /data/app.log (deleted)
lr-x------ 1 root root 64 Nov 29 15:44 10 -> /usr/local/bin/app.sh
l-wx------ 1 root root 64 Nov 29 15:44 2 -> pipe:[77388140]
```

Descriptor 1 points at `/data/app.log (deleted)`. You now know the process and the descriptor
number. To search every process at once without `lsof`, run
`find /proc/*/fd -lname '*(deleted)' 2>/dev/null`. Each result is a path such as
`/proc/3568/fd/1`, which gives you the PID and the descriptor in one line.

## Step 3: Get the Space Back Without a Restart

The link `/proc/3568/fd/1` still opens the deleted file. Truncating it through that path sets the
file's size to zero, and the filesystem frees the blocks:

```sh
: > /proc/3568/fd/1
df -h /data
lsof +L1
```

```text
Filesystem      Size  Used Avail Use% Mounted on
tmpfs           200M     0  200M   0% /data
COMMAND  PID USER   FD   TYPE DEVICE SIZE/OFF NLINK NODE NAME
app.sh  3568 root    1w   REG  0,546       40     0    2 /data/app.log (deleted)
```

(Depending on timing, `lsof` also lists the `sleep` child here, with the same small size. Output
in this post shows what each run printed.)

`:` is the shell's no-op command, so `: > file` opens the file for writing with truncation and
writes nothing. `df` drops to 0. The process is still running, and `lsof` still lists the file,
now 40 bytes: the one line written since the truncate. It stays on that list until the process
closes the descriptor.

This works cleanly because `app.sh` writes in append mode, so its next write lands at the new end of
the file. An application that opened its log without append mode keeps writing at its old offset,
and the file becomes sparse. The space is still freed, but `lsof` keeps reporting the old size.
(I checked this in a separate run with `APPEND=0`: `df` dropped to 4.0K, and `lsof` still showed
52429120 bytes.) The
`copytruncate` section below shows the same effect.

This throws away everything in that log. If you need it, copy it out first while it is still
readable through the same path:

```sh
cp /proc/3568/fd/1 /somewhere/with/space/app.log.recovered
```

There are two other ways to free the space:

- Restart the service. The process closes every descriptor, and the kernel frees the file. This is
  the cleanest option when a restart is acceptable.
- Send the signal the service uses to reopen its logs, for example `nginx -s reopen` or `SIGHUP`
  for many daemons. The service closes the deleted file and opens a new one at the original path.

Truncating through `/proc` is the emergency option. It gets the space back in seconds, with no
restart, at the cost of the log's content. Use it to stop a disk from filling, then fix the cause.

## Step 4: Stop the Repeat (the logrotate Trap)

Most deleted-but-open logs on a real server are not deleted by a person. `logrotate` deletes them
when a rotation rule doesn't match how the application writes its log.

### `create` without a reopen

This rule is a common default. `create` tells logrotate to rename `app.log` to `app.log.1` and
create a new, empty `app.log`. `rotate 2` keeps two old files:

```text
/data/app.log {
    rotate 2
    create
    missingok
}
```

To get a fresh 150 MB log, exit the container, run `./start-lab.sh` again, and start `app.sh` as in
the setup section. Then run the first rotation. `-f` forces a rotation even if the log isn't due
yet, and `-s` uses a scratch state file:

```sh
logrotate -f -s /tmp/st /etc/logrotate-create.conf
ls -l /data
ls -l /proc/$(pgrep -x app.sh)/fd/1
```

```text
-rw-r--r-- 1 root root         0 Nov 29 15:46 app.log
-rw-r--r-- 1 root root 157286760 Nov 29 15:46 app.log.1
l-wx------ 1 root root 64 Nov 29 15:46 /proc/3581/fd/1 -> /data/app.log.1
```

The rename didn't change the inode, so the application's descriptor now points at `app.log.1`. It
keeps writing there, and the new `app.log` stays at 0 bytes. Nobody told the application that its
log moved.

Run the same `logrotate` command twice more. The second rotation renames the application's file to
`app.log.2`. The third renames it to `app.log.3` and then deletes it, because `rotate 2` keeps only
two old files. This is the state after the third rotation, followed by `df -h /data`, `du -sh /data`,
and `lsof +L1`:

```text
-rw-r--r-- 1 root root 0 Nov 29 15:46 app.log
-rw-r--r-- 1 root root 0 Nov 29 15:46 app.log.1
-rw-r--r-- 1 root root 0 Nov 29 15:46 app.log.2
Filesystem      Size  Used Avail Use% Mounted on
tmpfs           200M  151M   50M  76% /data
0	/data
COMMAND  PID USER   FD   TYPE DEVICE  SIZE/OFF NLINK NODE NAME
app.sh  3581 root    1w   REG  0,546 157286960     0    2 /data/app.log.3 (deleted)
```

Every file on disk is empty, `du` reports 0, and `df` still shows 151M used. This is the situation
from the start of the post, created by a scheduled job. On a real server it builds up slowly, so
the disk alert fires days after the rotation that caused it.

![Three logrotate create rotations with no reopen. The app.sh fd 1 arrow stays on the same 150 MB inode while its name changes from app.log.1 to app.log.2 to app.log.3 (deleted), and new app.log, app.log.1, and app.log.2 files sit at 0 bytes. The result is df 151M and du 0. With a postrotate HUP, fd 1 reopens the new app.log and df ends at 12K.](/assets/images/posts/linux-deleted-log-disk-space/logrotate-create-trap.svg)

### The fix: `postrotate` tells the application to reopen

A `postrotate` script runs after the rename. Use it to make the application reopen its log, with
the signal or reload command the application supports:

```text
/data/app.log {
    rotate 2
    create
    missingok
    postrotate
        pkill -HUP -x app.sh
    endscript
}
```

Start from a fresh lab again and run the same three rotations with
`/etc/logrotate-postrotate.conf`:

```text
== rotation 1 (postrotate HUP)
-rw-r--r-- 1 root root       120 Nov 29 15:46 app.log
-rw-r--r-- 1 root root 157286640 Nov 29 15:46 app.log.1
l-wx------ 1 root root 64 Nov 29 15:46 /proc/3581/fd/1 -> /data/app.log
...
== rotation 3 (postrotate HUP)
-rw-r--r-- 1 root root 120 Nov 29 15:46 app.log
-rw-r--r-- 1 root root 120 Nov 29 15:46 app.log.1
-rw-r--r-- 1 root root 120 Nov 29 15:46 app.log.2
Filesystem      Size  Used Avail Use% Mounted on
tmpfs           200M   12K  200M   1% /data
```

After each rotation the descriptor points at the new `app.log`, which starts receiving lines. On
the third rotation the 150 MB file is deleted with nobody holding it, so its space is freed. `df`
drops to 12K and `lsof +L1` prints nothing.

For real services, use the reload the service documents. Distribution packages usually ship the
right rule already, for example `/etc/logrotate.d/nginx` with a `postrotate` that signals nginx.
The rules to check are the ones your team wrote for its own applications.

### `copytruncate`: when the application can't reopen

Some applications have no way to reopen their log. For those, `copytruncate` copies the log to
`app.log.1` and then truncates the original in place, so the application's descriptor stays valid.
The rule is in `/etc/logrotate-copytruncate.conf`. It has three costs, and I hit two of them in the
lab.

First, the copy needs free space equal to the size of the log. With the 150 MB log on the 200 MB
disk, only 50 MB was free, and the rotation failed:

```text
error: error writing to /data/app.log.1: No space left on device
error: error copying /data/app.log to /data/app.log.1: No space left on device
```

That is the worst moment for it to fail, because a large log on a nearly full disk is exactly when
you need rotation to work.

Second, the application must write in append mode (`O_APPEND`). I restarted the app with
`FILLER=50M` so the copy would fit. In append mode, rotation worked: `app.log` was back to 120
bytes. Then I restarted the app with `APPEND=0`, which opens the log without `O_APPEND`, and
rotated again:

```sh
ls -ls /data
```

```text
    4 -rw-r--r-- 1 root root 52429080 Nov 29 15:48 app.log
51204 -rw-r--r-- 1 root root 52428960 Nov 29 15:48 app.log.1
```

`ls -s` adds a first column with the space each file actually uses, in KB. `app.log` claims to be
52,429,080 bytes (50 MiB) but uses only 4 KB on disk. Without `O_APPEND`,
the application's next write goes to its old offset, 50 MB into the file. The file gets a 50 MB
hole that reads as zero bytes. It doesn't use disk on most filesystems, but tools that read or ship
the log see 50 MB of zeros.

Third, the [logrotate man page](https://man7.org/linux/man-pages/man8/logrotate.8.html) warns
that lines written between the copy and the truncate can be lost. I didn't try to measure that.

So `copytruncate` is a fallback, not a default. Use it only for applications that can't reopen
their log, check that they write in append mode, and make sure the disk has room for a second copy.

## Containers and Kubernetes

The same rule applies inside containers. A process in a container can hold a deleted file on a
volume or in its writable layer, and the space stays used on the host disk behind it. You can find
it from inside that container with the steps above, or as root on the host, where `lsof +L1` and
`/proc` see every process. (I didn't test the host side for this post; on Docker Desktop the "host"
is the Linux VM, not your Mac.)

The usual advice for containers is to log to standard output and let the runtime rotate, for
example `max-size` and `max-file` for Docker's `json-file` log driver, or the kubelet's
`containerLogMaxSize` and `containerLogMaxFiles` in Kubernetes. I didn't test those settings for
this post; check them in the
[Docker](https://docs.docker.com/engine/logging/drivers/json-file/) and
[Kubernetes](https://kubernetes.io/docs/concepts/cluster-administration/logging/) docs.

## Clean Up

```sh
exit
./stop-lab.sh
```

## Summary

- `rm` removes a name, not data. While any process has a file open, its blocks stay allocated:
  `df` counts them and `du` can't see them.
- When `df` is much higher than `du`, run `lsof +L1`. Without `lsof`, list `/proc/<pid>/fd` and
  look for `(deleted)`.
- To get space back without a restart, truncate the file through `/proc/<pid>/fd/<n>`. Copy it
  first if you need the content, then fix the cause.
- `logrotate` with `create` and no `postrotate` reopen leads straight back to this problem. Add
  the reload or signal your application supports.
- Use `copytruncate` only when the application can't reopen its log. It needs room for a full
  copy and an application that writes in append mode.

As a next step, run `lsof +L1` on one of your busiest servers now, before the next disk alert, and
check the `logrotate.d` rules your team wrote for its own services.

## Resources

- [unlink(2)](https://man7.org/linux/man-pages/man2/unlink.2.html)
- [proc_pid_fd(5)](https://man7.org/linux/man-pages/man5/proc_pid_fd.5.html), `/proc/<pid>/fd`
- [lsof(8)](https://man7.org/linux/man-pages/man8/lsof.8.html), the `+L` option
- [logrotate(8)](https://man7.org/linux/man-pages/man8/logrotate.8.html): `create`, `copytruncate`, `postrotate`
