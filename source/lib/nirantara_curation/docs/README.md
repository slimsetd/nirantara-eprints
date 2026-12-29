# NIRANTARA — Digital Curation & Information Lifecycle Management

Version 0.2.1 — development preview. Free and open source.

*Managing Knowledge Across Its Lifecycle.*

Developed by the Difoss Development Team for EPrints 3.4.7. NIRANTARA is an independent staff-only advisory dashboard for published deposits. It does not modify EPrints records, documents, permissions, schemas, or retention schedules. No direct IRStats2 database queries; no network requests.

## Reading the dashboard

- **Collection quality review** — missing title, creator, publication year, type, non-volatile documents, registered main file, uncertain security/embargo or possible duplicate DOI/title-year. Legitimate metadata-only deposits, related editions, corrections and translations may be flagged; inspect before action.
- **Retention appraisal candidate** — no listed quality flag, age at least 1,826 days from the archive datestamp, explicit download count of 0–2 during a window of at least 365 days ending no more than 90 days before today, and all non-volatile primary documents have registered nonempty main-file metadata, public security and no embargo recorded. This is a review queue, not a disposal authorisation. Current public settings do not establish historical exposure or actual web accessibility.
- **Lifecycle monitoring** — mature deposit without meeting the candidate criteria; this includes unknown usage and higher observed use.
- **Deposit age unknown** — missing, invalid or future archive datestamp, unless a quality flag already takes precedence.
- **Routine stewardship** — younger deposit without a quality flag. Review notes remain separate.

Five exclusive categories reconcile to the archived deposit count. Overlapping flags are not summed as categories. Publication year and last modification date are separate from the archive datestamp; publication age is never used as a proxy for exposure. A duplicate DOI or normalized title/year is a warning, not proof of duplicate content. No PDF hash, anonymous HTTP or actual file check is carried out; use AKSARA for local file readiness. Classification is independent of human decisions.

Example thresholds are configurable by the archive administrator. They are NOT institutional retention schedules, proof of low scholarly value, or substitutes for legal/archival appraisal, legal holds, policy, uniqueness, citation, preservation and research value. Restricted or embargoed collections are not penalized for low downloads. A malformed or missing input supplies no usage evidence, hence no retention candidates.

## Optional evidence input

The operator can provide UTF-8 tab-separated snapshots with exact headers, one row per ID, no embedded tabs or newlines. They reside in the archive's non-public config directory:

    archives/ARCHIVE_ID/cfg/nirantara-data/usage.tsv
    archives/ARCHIVE_ID/cfg/nirantara-data/register.tsv

Usage header:

    eprintid    period_start    period_end    downloads    source

Use actual tabs. The source is a verified aggregate report prepared from IRStats2 or another trusted source, with one common inclusive period and source label. No raw IP addresses, user data or Apache logs. Explicit zero requires a verified count of zero, not lack of a row in a report. Missing IDs are unknown. Period must end no later than current UTC date. A record deposited after the start has partial exposure. The plugin cannot verify snapshot completeness or prove past public availability; check both before considering appraisal.

Register header:

    eprintid    decision    review_date    next_review    reviewer    reason

Decisions: pending, retain, preserve, enrich, investigate, retention_review. No delete/destruction decision. Review date must not be future; next review is optional and must not precede review date. Reviewer and reason required; use a role or authorised staff identity. One latest review per deposit; not a full, tamper-evident history or formal retention schedule. The CLI importer maintains prior snapshots. Never put confidential personal information in the reason. Imported reviews do not change deposit or classification. Preservation follow-up filters records with missing registered main-file metadata or a reviewer decision to preserve; it is not a physical-file audit or preservation ranking.

Use the bundled input importer with a validated archive ID. It writes only these optional sidecar files, not repository deposit tables or documents. Missing data is a supported starting state. Exports are administrative data, UTF-8 CSV with spreadsheet formula neutralisation; keep private.

## Web curation register (0.2.0)

Click the item ID / Review link or use the direct deposit ID lookup on the dashboard. Select a decision, enter a reason, optionally set the next review date, and save. The current authenticated administrator's or authorised editor's repository user ID and UTC date/time are recorded. Each successful save appends a separate history event; a web decision supersedes the imported TSV snapshot for that item but never modifies the snapshot. The latest 100 events per item are shown in the web history. Due-for-review and preservation-follow-up filters and CSV use the latest decision. The automated assessment is unchanged.

Web writes require an explicitly provisioned, non-public archive directory `cfg/nirantara-web` containing a private `form.key` (64 hexadecimal characters from a cryptographically secure random source) and `journal.lock`. The PHP/Perl/Apache web runtime account needs write access; the CLI EPrints account needs read access. No public URL must expose this directory. A missing or unsafe directory, invalid journal, expired form or insufficient permission fails closed. There is no automatic migration of TSV history. The journal is private JSON, bounded to 8 MiB and 10,000 total events; backup it regularly along with the existing TSV inputs. It is not a tamper-proof or formally authorised retention schedule. It must never be published on GitHub. Application-level record status, reviewer ID, signed POST and revision checks prevent ordinary accidental overwrites or replay. Native EPrints form handling is retained. No file/document content, metadata, access permissions, or schema is changed; native EPrints flash messages may use its normal user-message database table.

Version 0.2.1 development upgrade is derived from a verified 0.2.0 EPM and checked against the original source manifest; use the supplied build script. Web operation for editors still requires live EPrints verification. XLSX, policy editor and direct IRStats2 integration are not included in this release.

## Staff access (0.2.1)

- Administrator: view dashboard and review history, export CSV, record advisory decisions, schedule next review.
- Editor: same NIRANTARA review permissions when enabled. The package enables this by default.
- User, minuser, other account types and anonymous visitors: denied dashboard, CSV and review writes even when the URL is accessed directly.
- Policy thresholds and enablement remain server-side configuration; no web configuration or automated destruction is provided.

**Scope:** editor permission is archive-wide, not restricted by EPrints subject/division-level editorial assignments. All editors of this archive can see collection assessment results, private reviewer notes and exports through NIRANTARA, and append decisions. Enable it only for trusted curation staff. To keep admin-only access, create a later-loading archive-local config file, e.g. `archives/ARCHIVE_ID/cfg/cfg.d/zzz_nirantara_local.pl`, containing:

    $c->{nirantara_allow_editor}=0;

Test the archive configuration and reload the web server using your normal deployment procedure. Do not modify the EPM-managed configuration file. The role check is shared by rendering, CSV export, token generation and signed POST authorization; actor identity continues to come from the authenticated user. Missing or invalid role-setting values deny editors. Existing journal, form key, TSV inputs, historic decisions and screening logic are unchanged.

## Installation

Target EPrints 3.4.7. Native EPM requires the Bazaar ingredient locally but no public Bazaar account or review. Build and smoke-test demo first. Follow README-BUILD.md in the source distribution. Enable in an intended test archive only. Admin → Editorial Tools → NIRANTARA. Verify category counts, no fabricated zero use, filters, CSV, and role denial. Existing packages/themes are not dependencies.

To deactivate, disable EPM in the target archive, regenerate static pages, and reload Apache. Remove package only once disabled in every archive. Sidecar snapshots are retained outside EPM-managed paths. Maintain backups according to institutional policy. No deposit is removed.

## Validation and limits

140 mock checks were run during development against the classifier, strict TSV inputs, role checks and simulated EPrints APIs and DOM. Native build, unpack, installation, UI and CSV must pass on target EPrints before a public preview is published. Default scan bounds: 20,000 archive deposits and 100,000 document objects (including documents outside archive); oversized collection refuses partial statistics. Maximum input: 8 MiB and 100,000 rows. Each request scans bounded datasets; large archives may need cached/offline reports in a future version. Custom metadata fields and storage are not certified.

## Credits

Lead Developer: Dwi Fajar Saputra — dwifajar@upnvj.ac.id
Technical Support: halo@setiadifoss.org
Website: https://holding.setiadifoss.org
Subscribe on YouTube: https://youtube.com/@difoss

Difoss contributions licensed LGPL-3.0-only; GNU GPL and LGPL texts accompany this package. EPrints is supplied by EPrints Services, University of Southampton. This separate plugin uses its APIs; no endorsement is implied.
