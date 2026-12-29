# NIRANTARA — Digital Curation & Information Lifecycle Management for EPrints

**Free & open source · v0.2.1 public preview · LGPL-3.0-only**

*Managing Knowledge Across Its Lifecycle.*

NIRANTARA helps repository staff examine collection quality, monitor the lifecycle of published deposits and document human curation decisions. It separates automated assessment from professional judgment. Developed by the Difoss Development Team for EPrints 3.4.7.

[Download NIRANTARA](https://github.com/slimsetd/nirantara-eprints/releases/tag/v0.2.1) · [Installation guide](INSTALL.md) · [Detailed documentation](source/lib/nirantara_curation/docs/README.md) · [Difoss website](https://holding.setiadifoss.org) · [Subscribe on YouTube](https://youtube.com/@difoss)

## What NIRANTARA does

- Screens published deposits for collection quality indicators, possible duplicate metadata and lifecycle monitoring.
- Uses archive accession date, rather than publication year, to assess deposit age.
- Accepts optional verified aggregate usage evidence; missing evidence is unknown, never zero.
- Identifies candidates for human retention appraisal under configurable, conservative criteria.
- Allows trusted Administrators and Editors to record advisory decisions, review reasons and next-review dates, with an authenticated reviewer identity and history.
- Exports filtered collection assessments and the latest review decision as UTF-8 CSV.
- Keeps web-review history separately from imported evidence and leaves EPrints records, documents, permissions and schema unchanged. No automated deletion.

**Important:** Editor access is archive-wide by default. It is not restricted to a subject or division. Administrators can disable Editor access in an archive-local configuration. Retention recommendations are not an institutional retention schedule or disposal authorization. NIRANTARA does not verify access by anonymous web users, local document integrity, long-term preservation, or actual historical availability. [AKSARA](https://github.com/slimsetd/aksara-eprints) complements NIRANTARA for local file/access readiness. No direct IRStats2 integration or XLSX export in this version.

<!-- DIFOSS-DOWNLOADS-START -->
## GitHub usage statistics

| Indicator | Count |
|---|---:|
| Source / Release ZIP downloads | 0 |
| EPM downloads | 0 |
| Other release asset downloads | 0 |
| Total release asset downloads | 0 |
| Git clones (14 days) | Not measured |
| Unique cloners (14 days) | Not measured |
| Repository views (14 days) | Not measured |

Release asset counts updated: Initial counters; not yet refreshed from GitHub API.
Traffic last measured: Not measured.

Counts are cumulative download events for explicitly uploaded assets in all currently published releases (including previews), not unique users, installations or repositories. The ZIP count covers uploaded ZIP assets; GitHub-generated source archives and git clones are not included in that count. Traffic is a separate rolling 14-day measure requiring owner access, and is not added to downloads. If traffic cannot be retrieved, the previous value and its observation time are retained.
<!-- DIFOSS-DOWNLOADS-END -->

## Installation and validation

Use the release EPM and checksum; see [INSTALL.md](INSTALL.md) for a fresh installation and optional private web register setup. Local EPM tooling is used; no public Bazaar listing or account is required. Do not overwrite an existing installation; follow a backed-up upgrade plan.

The project was exercised in a local EPrints 3.4.7 demonstration archive with thousands of records; prior development validated the dashboard, review history and CSV. Version 0.2.1 passed 140 simulated Perl regression checks including Editor authorization. Test the actual release in your own staging archive; it is not certified for production/custom deployments.

Run the offline test suite from the repository root:

```sh
perl tests/report.t
(cd source && sha256sum -c SHA256SUMS.txt)
```

## Credits and support

**Difoss Development Team**
Lead Developer: Dwi Fajar Saputra
Support: [halo@setiadifoss.org](mailto:halo@setiadifoss.org)
[Website](https://holding.setiadifoss.org) · [YouTube @difoss](https://youtube.com/@difoss)

License: LGPL-3.0-only. The EPrints platform is supplied by EPrints Services, University of Southampton. NIRANTARA is an independent plugin; no endorsement is implied. See [NOTICE.md](NOTICE.md) and [LICENSES](LICENSES/).
