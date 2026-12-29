# Installation — NIRANTARA v0.2.1

## Requirements and precautions

- EPrints 3.4.7, Perl and local native EPM tooling (Bazaar ingredient), with database and Apache working.
- This guide assumes a conventional Debian/Ubuntu installation at /opt/eprints3, with the EPrints CLI account named eprints. Adjust paths and service procedures for other deployments.
- Choose a **test archive** and back up its database, configuration, documents and existing extensions separately before maintenance. Do not install over an existing NIRANTARA instance. The EPM package is global; enabling is archive-specific.
- Trusted Editors can view all archive-wide NIRANTARA review notes, data and exports by default. If this does not fit local policy, configure admin-only access **before public service resumes**. No automated deletion is provided.

## 1. Download and verify

Download `nirantara_curation-0.2.1.epm` and `nirantara_curation-0.2.1.epm.sha256` from [v0.2.1 Releases](https://github.com/slimsetd/nirantara-eprints/releases/tag/v0.2.1). Place them in the same local directory readable by the eprints account (and accessible through its parent directories). From that directory:

```sh
sha256sum -c nirantara_curation-0.2.1.epm.sha256
```

Stop if verification fails. The source ZIP and its checksum are also available.

## 2. Install and enable a new instance

Set ARCH to your real archive ID and PKG to the absolute path of the verified EPM. Run in an administrator shell with sudo privileges:

```sh
ARCH=YOUR_ARCHIVE_ID
PKG=/absolute/path/nirantara_curation-0.2.1.epm
cd /opt/eprints3
sudo -u eprints bin/epadmin --version
sudo -u eprints bin/epadmin test "$ARCH"
sudo -u eprints ingredients/bazaar/tools/epm list
```

If NIRANTARA appears in the list, stop and follow an upgrade plan instead. If its files or configuration already exist, do not overwrite them. Verify absence of `lib/epm/nirantara_curation`, `lib/plugins/EPrints/Plugin/Screen/Nirantara.pm`, `lib/nirantara_curation` and existing archive-specific NIRANTARA configuration and assets. The exact payload list is in `source/SHA256SUMS.txt`.

During a maintenance window, stop Apache per your deployment procedure. For a conventional Debian/Ubuntu installation:

```sh
sudo service apache2 stop
sudo -u eprints ingredients/bazaar/tools/epm install "$PKG"
sudo -u eprints ingredients/bazaar/tools/epm list
sudo -u eprints ingredients/bazaar/tools/epm enable "$ARCH" nirantara_curation
sudo -u eprints bin/epadmin test "$ARCH"
```

Run each step individually. Stop if any command fails or the package version is not 0.2.1. Ensure any EPM-managed directories created by the installer have suitable eprints ownership; never recursively change ownership of the whole installation.

Optional admin-only local policy: using your normal archive configuration workflow, create a new, later-loading file `archives/YOUR_ARCHIVE_ID/cfg/cfg.d/zzz_nirantara_local.pl` (do not overwrite an existing file):

```perl
$c->{nirantara_allow_editor}=0;
```

After changes, test the archive and generate static files, then restart web service:

```sh
sudo -u eprints bin/epadmin test "$ARCH"
sudo -u eprints bin/generate_static "$ARCH" --reload
sudo apache2ctl configtest
sudo service apache2 start
```

Access **Admin → Editorial Tools → NIRANTARA**. The dashboard works without evidence or a web journal. Without a provisioned private journal, web decision saving is disabled.

## 3. Optional: enable private web curation decisions

From the extracted *source ZIP* (or cloned repository), run this optional helper only after the site is working, with the archive ID and its own public base URL (including port if needed):

```sh
sudo bash scripts/provision_web_register.sh YOUR_ARCHIVE_ID https://repository.example.org
```

This helper targets the conventional Apache/EPrints installation described above. It creates a new private `cfg/nirantara-web` directory with a random form signing key, lock and empty journal. The Apache worker can write journal entries; the eprints CLI group can read the key and journal. It refuses to replace an existing directory or key. Public probe checks cover common URL paths only; the administrator **must** establish that all web aliases, proxy routes and Apache configuration deny access to the complete private directory before running the helper. Review the script and permissions before use. This helper has been syntax- and fixture-checked, not installed on a second real server.

Under **Curation register**, select an archived test deposit and save a decision with a reason. A subsequent save should append history, not delete prior entries. Check Administrator, trusted Editor (if enabled), ordinary User and logged-out direct URLs separately. Test CSV exports and next-review/preservation filters. Ordinary users must get no dashboard, file export or review-form access.

Regularly back up `cfg/nirantara-web` and `cfg/nirantara-data` privately, without logging keys or evidence. Never upload them to GitHub. Do not recreate these directories on upgrade.

## 4. Optional: evidence import

The `templates/usage.tsv` and `templates/register.tsv` files contain header-only templates. Fill them with authorized verified aggregate evidence or reviewer records; no personal data or raw access logs. For UTF-8 TSV validation:

```sh
python3 scripts/import_nirantara.py YOUR_ARCHIVE_ID usage /path/to/usage.tsv --validate-only
```

The importer can save an approved private snapshot when run as root, after verifying the chosen group and that both Apache and the CLI can read it. Inspect `--help` and the [detailed documentation](source/lib/nirantara_curation/docs/README.md). Missing usage remains unknown; explicit zero is only valid when verified.

## 5. Upgrade, rollback, deactivate

This public preview is intended for staging. For an existing version, first preserve the package, EPM-managed files, archive-specific overrides and all private journals/evidence in a root-only backup. Compare the old and new EPM payloads and source hashes. Quiesce the site, verify baseline report and journal bytes, disable only NIRANTARA in each affected archive using native EPM, uninstall only that package, install the new verified EPM, re-enable and compare results. Do not use --force or overwrite customizations. Review the upgrade with your system administrator; do not apply the fresh-install steps on top of an existing instance.

To deactivate in one archive, use the native EPM command `sudo -u eprints ingredients/bazaar/tools/epm --retain disable "$ARCH" nirantara_curation` from /opt/eprints3 during maintenance. Test archive, regenerate static files and restart Apache. Disable in all enabled archives before uninstalling the global EPM. No instruction here deletes journal/evidence, deposits or documents. Keep the private backups.
