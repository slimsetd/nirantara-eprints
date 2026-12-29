# Source and build verification

The release payload is the checked EPM built for EPrints 3.4.7. The `source/` tree matches the packaged payload and EPM metadata; `source/SHA256SUMS.txt` pins all ten files.

```sh
(cd source && sha256sum -c SHA256SUMS.txt)
perl tests/report.t
```

For source development, use a separate EPrints 3.4.7 test installation. Inspect `source/metadata/nirantara_curation.xml` and the manifest. Native EPM can build a package from those relative-to-lib paths; do not stage files over an existing installed plugin. Native unpack of the result must exactly match `source/lib/`. The release EPM has this comparison performed against the native development build.

The versioned reproduction tools in `development/` are retained for the original Difoss upgrade workflow: they require the previous v0.2.0 EPM, its SHA256 checksum, the tested source and the specific Difoss/demo development paths. They are not a general install script. To reproduce that upgrade, place the contents of development/ together with the root source/ and tests/ in an isolated developer folder before invoking build_upgrade.sh. Most users should download the verified EPM and follow [INSTALL.md](INSTALL.md).
