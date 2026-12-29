#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-3.0-only
# Conventional Ubuntu/Debian EPrints 3.4.7 deployment, fresh journal only.
set -Eeuo pipefail
umask 077
die(){ echo "STOP: $*" >&2; exit 1; }
[[ $(id -u) == 0 && $# == 2 ]] || die 'Usage as root: provision_web_register.sh ARCHIVE_ID https://repository.example.org'
ARCH=$1
URL=${2%/}
[[ "$ARCH" =~ ^[A-Za-z0-9_-]+$ ]] || die 'Invalid archive ID.'
[[ "$URL" =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || die 'Supply the archive origin, without a path, user info or query.'
EP=/opt/eprints3
CFG="$EP/archives/$ARCH/cfg"
DIR="$CFG/nirantara-web"
[[ -d "$CFG" && ! -L "$EP/archives/$ARCH" && ! -L "$CFG" ]] || die 'Unknown / unsafe archive path.'
[[ -f "$CFG/epm/nirantara_curation" && ! -L "$CFG/epm/nirantara_curation" ]] || die 'Enable NIRANTARA first.'
[[ ! -e "$DIR" && ! -L "$DIR" ]] || die 'Existing register must be preserved. No files changed.'
command -v python3 >/dev/null
command -v curl >/dev/null
command -v sudo >/dev/null
DUMP=$(apache2ctl -t -D DUMP_RUN_CFG 2>&1)
WEB_USER=$(sed -n 's/^[[:space:]]*User: name="\([^"]*\)".*/\1/p' <<<"$DUMP")
[[ "$WEB_USER" =~ ^[A-Za-z_][A-Za-z0-9_.-]*$ && "$(id -u "$WEB_USER")" != 0 ]] || die 'Cannot establish non-root Apache worker.'
WEB_UID=$(id -u "$WEB_USER")
CLI_GID=$(id -g eprints)
sudo -u "$WEB_USER" test -x "$CFG"
sudo -u eprints test -x "$CFG"
curl -fsS --max-time 20 -o /dev/null "$URL/"
echo 'Confirm Apache aliases/reverse proxy and virtual hosts cannot serve the private archive cfg directory.'
read -r -p 'Type PRIVATE to confirm the server configuration was reviewed: ' ans
[[ "$ans" == PRIVATE ]] || die 'No journal created.'
# No secret before harmless path tests. Refuse preexisting paths, including a race.
mkdir -m 0700 "$DIR"
chown "$WEB_UID:$CLI_GID" "$DIR"
chmod 2750 "$DIR"
PROBE=''
BODY=$(mktemp)
cleanup(){
    local rc=$?
    [[ -z "$PROBE" ]] || rm -f -- "$PROBE"
    rm -f -- "$BODY"
    if ((rc)); then
        echo "Provision stopped. Inspect the new directory $DIR; do not overwrite an existing signing key or journal." >&2
    fi
}
trap cleanup EXIT
PROBE=$(sudo -u "$WEB_USER" mktemp "$DIR/public-probe-XXXXXXXX")
NAME=$(basename "$PROBE")
VALUE="NIRANTARA-PRIVATE-PROBE-$NAME"
printf '%s\n' "$VALUE" > "$PROBE"
chmod 0640 "$PROBE"
for p in "cfg/nirantara-web/$NAME" "nirantara-web/$NAME" "archives/$ARCH/cfg/nirantara-web/$NAME"; do
    status=$(curl -sS --max-time 20 --max-filesize 2097152 -o "$BODY" -w '%{http_code}' "$URL/$p")
    if grep -Fq "$VALUE" "$BODY"; then die 'Private path exposed; no key created.'; fi
    echo "Private path probe: HTTP $status"
done
rm -f -- "$PROBE"
PROBE=''
python3 - "$DIR" "$WEB_UID" "$CLI_GID" <<'PY'
import os,secrets,sys
from pathlib import Path
d=Path(sys.argv[1]);uid,gid=map(int,sys.argv[2:])
for name,data,mode in [('form.key',(secrets.token_hex(32)+'\n').encode(),0o440),('journal.lock',b'',0o600),('journal.json',b'[]\n',0o640)]:
    fd=os.open(d/name,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
    with os.fdopen(fd,'wb') as f:
        f.write(data); f.flush(); os.fsync(f.fileno())
        os.fchown(f.fileno(),uid,gid);os.fchmod(f.fileno(),mode)
PY
sudo -u "$WEB_USER" test -w "$DIR"
sudo -u "$WEB_USER" test -r "$DIR/form.key"
sudo -u "$WEB_USER" test -w "$DIR/journal.lock"
sudo -u "$WEB_USER" test -r "$DIR/journal.json"
sudo -u eprints test -r "$DIR/form.key"
sudo -u eprints test -r "$DIR/journal.json"
echo 'Private register provisioned. Review access paths and test saving an advisory review on a test deposit. Never share these files.'
