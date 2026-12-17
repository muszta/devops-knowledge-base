# Linux Basics

**Linux** is the operating system that runs the vast majority of servers, cloud instances, and containers. As a DevOps engineer you'll spend much of your time in a **shell** on Linux machines — navigating the **filesystem**, managing **permissions**, **users**, **processes**, and **services**, reading **logs**, and automating tasks with **shell scripts**.

---

## Distributions

| Family | Distros | Package Manager | Common Use |
|---|---|---|---|
| **Debian** | Debian, Ubuntu | `apt` (`.deb`) | Cloud VMs, desktops, containers |
| **Red Hat** | RHEL, Rocky, AlmaLinux, Fedora, Amazon Linux 2023 | `dnf` / `yum` (`.rpm`) | Enterprise servers |
| **Alpine** | Alpine Linux | `apk` | Tiny container base images (musl libc) |
| **SUSE** | SLES, openSUSE | `zypper` | Enterprise (EU) |

---

## Filesystem Hierarchy

Everything in Linux is a **file** under a single root `/` (no drive letters).

| Path | Contents |
|---|---|
| `/` | Root of the filesystem |
| `/bin`, `/usr/bin` | User binaries (`ls`, `cp`, `grep`) |
| `/sbin`, `/usr/sbin` | System admin binaries |
| `/etc` | System configuration files |
| `/home` | User home directories (`/home/alice`) |
| `/root` | Root user's home |
| `/var` | Variable data — logs (`/var/log`), caches, spool |
| `/tmp` | Temporary files (often cleared on reboot) |
| `/opt` | Optional / third-party software |
| `/proc`, `/sys` | Virtual filesystems exposing kernel & process info |
| `/dev` | Device files (`/dev/sda`, `/dev/null`) |
| `/mnt`, `/media` | Mount points |
| `/boot` | Kernel and bootloader files |

> 💡 Paths starting with `/` are **absolute**; others are **relative** to the current directory. `~` = your home, `.` = current dir, `..` = parent.

---

## Essential Commands

### Navigation & Files
```bash
pwd                      # print working directory
ls -lah                  # list all files, long format, human sizes
cd /var/log              # change directory
mkdir -p a/b/c           # create nested directories
touch file.txt           # create empty file / update timestamp
cp -r src/ dest/         # copy recursively
mv old.txt new.txt       # move / rename
rm -rf dir/              # remove recursively (careful!)
ln -s /path/target link  # create symbolic link
find / -name "*.conf" -type f 2>/dev/null   # find files
du -sh *                 # size of each item in current dir
df -h                    # disk usage per filesystem
```

### Viewing & Searching Text
```bash
cat file                 # print whole file
less file                # page through file (q to quit)
head -n 20 file          # first 20 lines
tail -f /var/log/syslog  # follow a log in real time
grep -rin "error" /var/log   # recursive, case-insensitive, line numbers
wc -l file               # count lines
sort file | uniq -c      # count unique lines
cut -d: -f1 /etc/passwd  # extract field 1 using ':' delimiter
awk '{print $1}' access.log      # print first column
sed -i 's/foo/bar/g' file        # in-place find & replace
```

### Pipes & Redirection

| Syntax | Meaning |
|---|---|
| `cmd1 \| cmd2` | Pipe stdout of cmd1 into cmd2 |
| `cmd > file` | Redirect stdout (overwrite) |
| `cmd >> file` | Redirect stdout (append) |
| `cmd 2> file` | Redirect stderr |
| `cmd > file 2>&1` / `cmd &> file` | Redirect stdout and stderr |
| `cmd < file` | Use file as stdin |
| `cmd1 && cmd2` | Run cmd2 only if cmd1 succeeds |
| `cmd1 \|\| cmd2` | Run cmd2 only if cmd1 fails |

---

## Permissions

```bash
$ ls -l script.sh
-rwxr-xr-- 1 alice devops 512 Dec 17 10:00 script.sh
│└┬┘└┬┘└┬┘   └─┬─┘ └──┬─┘
│ │  │  │      │      └── group
│ │  │  │      └── owner
│ │  │  └── others: r--
│ │  └── group: r-x
│ └── owner: rwx
└── type (- file, d dir, l link)
```

| Permission | File | Directory | Octal |
|---|---|---|---|
| **r** (read) | Read contents | List contents | 4 |
| **w** (write) | Modify | Create/delete files inside | 2 |
| **x** (execute) | Run as program | Enter (`cd`) | 1 |

```bash
chmod 755 script.sh      # rwxr-xr-x
chmod 600 ~/.ssh/id_ed25519   # rw------- (required for SSH keys)
chmod u+x,g-w file       # symbolic mode
chown alice:devops file  # change owner and group
chown -R www-data /var/www
umask                    # default permission mask (typically 022)
```

### Special Permissions

| Bit | Octal | Effect |
|---|---|---|
| **SUID** | 4000 | Executes as file owner (e.g., `passwd`) |
| **SGID** | 2000 | Executes as group / new files inherit dir group |
| **Sticky** | 1000 | Only owner can delete files in dir (e.g., `/tmp`) |

> ⚠️ Never use `chmod 777` to "fix" a permission problem — it grants everyone write access. Find the correct owner/group instead.

---

## Users & Groups

```bash
whoami / id              # current user and groups
sudo useradd -m -s /bin/bash bob   # create user with home dir
sudo passwd bob          # set password
sudo usermod -aG docker bob        # add to group (-a = append!)
sudo userdel -r bob      # delete user and home
groups bob               # list groups
su - bob                 # switch user
sudo -i                  # root shell
```

| File | Purpose |
|---|---|
| `/etc/passwd` | User accounts (name, UID, home, shell) |
| `/etc/shadow` | Hashed passwords (root-only) |
| `/etc/group` | Group definitions |
| `/etc/sudoers` | sudo rules — always edit with `visudo` |

> 💡 UID **0** is root. System/service accounts typically have UIDs below 1000.

---

## Processes

```bash
ps aux                   # all processes
ps -ef --forest          # process tree
top / htop               # live process monitor
pgrep -a nginx           # find processes by name
kill <PID>               # send SIGTERM (graceful)
kill -9 <PID>            # send SIGKILL (force, cannot be caught)
pkill -f "python app.py" # kill by pattern
nohup ./job.sh &         # run in background, survive logout
jobs / fg / bg           # job control
free -h                  # memory usage
uptime                   # load averages
lsof -i :8080            # what's using port 8080
```

| Signal | Number | Meaning |
|---|---|---|
| `SIGHUP` | 1 | Hangup / reload config |
| `SIGINT` | 2 | Interrupt (Ctrl+C) |
| `SIGKILL` | 9 | Force kill |
| `SIGTERM` | 15 | Graceful termination (default) |

---

## systemd & Services

**systemd** is the init system (PID 1) on nearly all modern distros.

```bash
systemctl status nginx
sudo systemctl start|stop|restart|reload nginx
sudo systemctl enable --now nginx   # start now + on boot
systemctl list-units --type=service --state=failed
sudo systemctl daemon-reload        # after editing unit files
```

Example unit file `/etc/systemd/system/myapp.service`:
```ini
[Unit]
Description=My App
After=network.target

[Service]
User=myapp
WorkingDirectory=/opt/myapp
ExecStart=/opt/myapp/bin/server --port 8080
Restart=on-failure
Environment=APP_ENV=production

[Install]
WantedBy=multi-user.target
```

---

## Package Managers

| Task | apt (Debian/Ubuntu) | dnf (RHEL/Fedora) | apk (Alpine) |
|---|---|---|---|
| Refresh index | `apt update` | `dnf check-update` | `apk update` |
| Install | `apt install nginx` | `dnf install nginx` | `apk add nginx` |
| Remove | `apt remove nginx` | `dnf remove nginx` | `apk del nginx` |
| Upgrade all | `apt upgrade` | `dnf upgrade` | `apk upgrade` |
| Search | `apt search nginx` | `dnf search nginx` | `apk search nginx` |

---

## Logs

```bash
journalctl -u nginx -f            # follow logs for a service
journalctl -b -p err              # errors since last boot
journalctl --since "1 hour ago"
tail -f /var/log/syslog           # Debian/Ubuntu
tail -f /var/log/messages         # RHEL family
dmesg -T                          # kernel ring buffer
```

> 💡 Log rotation is handled by **logrotate** (`/etc/logrotate.d/`) or by journald limits in `/etc/systemd/journald.conf`.

---

## Shell Scripting Basics

```bash
#!/usr/bin/env bash
set -euo pipefail          # exit on error, unset vars, pipe failures

NAME="${1:-world}"         # first arg with default
LOG_DIR="/var/log/myapp"

greet() {
  local who="$1"
  echo "Hello, ${who}!"
}

if [[ -d "$LOG_DIR" ]]; then
  echo "Log dir exists"
else
  mkdir -p "$LOG_DIR"
fi

for f in /etc/*.conf; do
  echo "Found: $f"
done

count=$(ls /etc | wc -l)   # command substitution
echo "Files in /etc: $count"

greet "$NAME"
exit 0
```

| Test | Meaning |
|---|---|
| `-f file` | File exists |
| `-d dir` | Directory exists |
| `-z "$var"` | String is empty |
| `"$a" == "$b"` | Strings equal |
| `$a -eq $b` / `-gt` / `-lt` | Numeric comparisons |
| `$?` | Exit code of last command (0 = success) |

> ⚠️ Always **quote variables** (`"$var"`) to avoid word-splitting bugs with spaces in filenames. Lint scripts with **ShellCheck**.

---

## Key Exam/Interview Points

- Everything is a file; config lives in `/etc`, logs in `/var/log`
- Permissions: **r=4, w=2, x=1**; `755` = rwxr-xr-x, `644` = rw-r--r--
- SSH private keys must be `600` or SSH refuses them
- `usermod -aG` — forgetting `-a` replaces all supplementary groups
- `kill` sends **SIGTERM (15)** by default; `kill -9` (SIGKILL) can't be caught or cleaned up
- **systemd** manages services: `systemctl enable --now`, logs via `journalctl -u`
- `apt` for Debian/Ubuntu, `dnf` for RHEL family, `apk` for Alpine
- `2>&1` redirects stderr to stdout; `&&` chains on success
- Start scripts with `#!/usr/bin/env bash` and `set -euo pipefail`
- Exit code **0 = success**, non-zero = failure

---

*Last updated: December 2026*
