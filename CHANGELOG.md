# Changelog

## 0.2.1 — development preview

- Permit trusted Editor accounts to use dashboard, CSV and signed curation reviews.
- Archive-specific setting restores admin-only mode; ordinary users and anonymous requests remain denied.
- Authorization tests cover role changes, direct access, actor identity and history preservation.
- No change to classification, journal format, existing data, access permissions or database schema. Live editor validation pending.

## 0.2.0 — development preview

- Admin-only web curation decisions with reason, next review date and UTC history.
- Latest web decision overlays imported snapshot; screening and CSV remain compatible.
- Signed expiring POST, stale revision checks, locked atomic journal and private archive storage.
- Original 66 tests plus 30 new tests; native deployment pending.


## 0.1.0 — initial development preview
- Admin-only lifecycle dashboard and exclusive collection review categories.
- Separate archive age from publication year and last modification.
- Flag metadata quality and possible DOI/title-year duplicates.
- Optional aggregate usage TSV: explicit zero distinct from unknown; window and access safeguards.
- Optional reviewer register TSV with review due dates, dashboard filters and CSV.
- No destructive operations, database schema changes, or changes to deposits.
