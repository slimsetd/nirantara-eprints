#!/usr/bin/env bash
# Package only. Does not install, enable/disable, or alter any live file.
set -Eeuo pipefail
umask 022
[[ $(id -u) -eq 0 ]] || { echo 'STOP: run as root in WSL';exit 1; }
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
EP=/opt/eprints3
BASE=/opt/eprints-dev/nirantara
REL="$BASE/releases"
OLD=nirantara_curation-0.2.0.epm
NEW=nirantara_curation-0.2.1.epm
DEV="$BASE/development/v0.2.1"
EPM="$EP/ingredients/bazaar/tools/epm"
trap 'echo "STOP: build failed. No live package was changed. Inspect error before retrying." >&2' ERR
echo '===== CHECK ORIGINAL EPM AND NEW SOURCE ====='
(cd "$REL"; sha256sum -c "$OLD.sha256")
(cd "$HERE/source";sha256sum -c SHA256SUMS.txt)
for target in "$REL/$NEW" "$REL/$NEW.sha256" "$DEV"; do
  if [[ -e "$target" || -L "$target" ]]; then
    echo "STOP: development release already exists: $target" >&2
    exit 1
  fi
done
cd "$EP"
VER=$(sudo -u eprints bin/epadmin --version 2>&1)
grep -Eq 'epadmin 3\.4\.7([[:space:]]|$)' <<< "$VER"
printf '%s\n' "$VER" | sed -n '1,3p'
sudo -u eprints perl -MFile::Slurp -e 'print "File::Slurp: PASS\n"'
sudo -u eprints bin/epadmin test demo
echo '===== RUN REGRESSION TESTS ====='
perl "$HERE/tests/report.t"
echo '===== PREPARE ISOLATED WORKSPACE ====='
WORK=$(mktemp -d /tmp/nirantara-v021.XXXXXX)
trap 'rc=$?; if [[ $rc -eq 0 ]]; then rm -rf -- "$WORK"; else echo "Review workspace: $WORK" >&2; fi; exit "$rc"' EXIT
chown eprints:eprints "$WORK"
cp -a "$HERE/source" "$WORK/source"
chown -R eprints:eprints "$WORK/source"
echo '===== PACKAGE VERIFIED SOURCE ====='
python3 "$HERE/repackage.py" "$REL/$OLD" "$WORK/source" "$HERE/baseline/SHA256SUMS.txt" "$WORK/$NEW"
chmod 644 "$WORK/$NEW"
install -d -o eprints -g eprints -m 755 "$WORK/check"
(cd "$WORK/check"; sudo -u eprints "$EPM" unpack "$WORK/$NEW")
diff -qr "$WORK/source/lib" "$WORK/check/lib"
echo 'NATIVE UNPACK BYTE COMPARISON: PASS'
sudo -u eprints perl -Iperl_lib -Iingredients/bazaar/plugins -Ilib/plugins -MEPrints -c "$WORK/check/lib/plugins/EPrints/Plugin/Screen/Nirantara.pm"
echo '===== SAVE DEVELOPMENT RELEASE ====='
install -d -o eprints -g eprints -m 2775 "$DEV"
cp -a "$WORK/source/." "$DEV/"
chown -R eprints:eprints "$DEV"
install -o eprints -g eprints -m 644 "$WORK/$NEW" "$REL/$NEW"
(cd "$REL";sha256sum "$NEW" > "$NEW.sha256";sha256sum -c "$NEW.sha256")
echo "EPM: $REL/$NEW"
echo '===== NIRANTARA 0.2.1 UPGRADE PACKAGE BUILD PASSED ====='
echo 'Existing EPrints installation, records and package were not modified. Send output before installing.'
