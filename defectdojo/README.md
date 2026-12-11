# import_govulncheck.py

Uploads the govulncheck reports written by the tlm `go-vulncheck` target
(`<build>/govulncheck/*.json`, where `<build>` is the CMake build
directory) to DefectDojo, one test per Go program.

```
DD_URL=https://defectdojo.example.com DD_API_KEY=... \
  ./import_govulncheck.py --report-dir <build>/govulncheck \
    --product-type couchbase-server --product couchbase-server \
    --version 8.0.0
```

Each version gets its own DefectDojo engagement, and each new build of
that version re-imports into it, replacing the previous build's results.

Run `./import_govulncheck.py --help` for all options.

Each report is filtered to the advisories that affect the program
(filtered copies go to `<build>/govulncheck-filtered/`) and uploaded with
DefectDojo's Govulncheck parser, which marks every finding Info.

The script then sets each finding's severity from the advisory's GHSA
(osv.dev) or CVE (cve.org) score, raised one level if the vulnerable function
is present in the binary. Advisories with no score are set to Info and
tagged `unscored`. The source of each severity, with a link, is recorded
in the finding's severity justification. Each finding is also tagged
`module`, `imported` or `called`: how close the program gets to the
vulnerable code (the module, the package or the function is in the
binary), so findings can be filtered by tag. This runs after every
upload, so changes are picked up. `--no-severity` skips it.

Two sources are needed because the Go vulnerability database has no
scores. osv.dev gives each Go advisory's GHSA and CVE aliases, and the
GHSA score, which most advisories have. cve.org is only asked for
advisories with no scored GHSA alias, since it has the CVE scores but
doesn't know Go advisory IDs. cve.org is used rather than NVD as it gets
the CNA's and CISA's scores first, and has no rate limit.

# jenkins-entrypoint.sh

Main script for the `govulncheck-defectdojo-scan` Jenkins job, a
non-blocking downstream job of each Couchbase Server build. With
`PRODUCT`, `RELEASE`, `VERSION` and `BLD_NUM` set for the build, it:

1. Finds the build's manifest in build-manifests and syncs it
2. Configures the build with the server build's CMake options and runs
   the `go-vulncheck` target, which builds only the Go programs
3. Runs `import_govulncheck.py`, with the product and product type both
   set to `PRODUCT`, and the engagement to `VERSION`

Builds from before the `go-vulncheck` target existed are skipped. Findings
don't fail the job; sync, build and import errors do.

The agent needs the server build toolchain, `repo` (launcher 2.61, see
CBD-6762) and `uv`, and network access to GitHub, goproxy.build.couchbase.com
(which serves internal Go modules), vuln.go.dev, osv.dev, cve.org and
DefectDojo. `DD_URL` and `DD_API_KEY` come from the job's credentials.

Master builds have `VERSION` 0.0.0, so they go into a `0.0.0` engagement.
