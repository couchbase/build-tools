#!/bin/bash -e

# Main script for the govulncheck-defectdojo-scan Jenkins job, which runs
# after each Couchbase Server build. It syncs that build's manifest, runs
# the tlm 'go-vulncheck' target (which builds only the Go programs) and
# imports the reports into DefectDojo with import_govulncheck.py. Each
# build is re-imported over the engagement for its version.
#
# Findings don't fail the job; sync, build or import errors do.

# Also set here, as the -e above is ignored when run as "bash <script>"
set -eo pipefail

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
. "${SCRIPT_DIR}/../utilities/shell-utils.sh"

usage() {
    echo "Usage: $0"
    echo "Set WORKSPACE, PRODUCT, RELEASE, VERSION and BLD_NUM for the build"
    echo "to scan, and DD_URL and DD_API_KEY for DefectDojo"
    exit 1
}

for var in WORKSPACE PRODUCT RELEASE VERSION BLD_NUM DD_URL DD_API_KEY; do
    chk_set ${var}
done
chk_cmd repo cmake uv

MANIFEST_REPO=ssh://git@github.com/couchbase/build-manifests

header "Finding manifest for ${PRODUCT} ${RELEASE} ${VERSION}-${BLD_NUM}"
cd "${WORKSPACE}"
clean_git_clone ${MANIFEST_REPO} build-manifests
SHA=$(git -C build-manifests log -1 --format='%H' \
    --grep "^${PRODUCT} ${RELEASE} build ${VERSION}-${BLD_NUM}$")
if [ -z "${SHA}" ]; then
    error "Build ${PRODUCT} ${RELEASE} ${VERSION}-${BLD_NUM} not found"
fi
MANIFEST=${PRODUCT}/${RELEASE}/${VERSION}.xml

header "Syncing ${MANIFEST} at ${SHA}"
# Start clean, so a run that failed half-way can't break this one; the
# ~/.reporef cache keeps the checkout fast
rm -rf src
mkdir src
cd src
# -g all, as an enterprise build needs the "notdefault,enterprise" projects
repo_init -u ${MANIFEST_REPO} -b ${SHA} -g all -m ${MANIFEST}
repo sync --jobs=8 --force-sync

# Releases from before the target was added can't be scanned; check the
# source rather than running cmake to find out
if ! grep -q 'go-vulncheck' tlm/cmake/Modules/FindCouchbaseGo.cmake; then
    header "No go-vulncheck target in this build; nothing to scan"
    exit 0
fi

# Production builds get Go modules, including internal ones like
# goxdcr/v8, from this proxy (set by CB_PRODUCTION_BUILD in tlm); tlm
# passes GOPROXY through when that's off
export GOPROXY=http://goproxy.build.couchbase.com/

header "Configuring"
# Start clean, so no reports are left from a previous build (downloaded
# Go modules and cbdeps stay cached in ~/.cbdepscache)
rm -rf build
mkdir build
cd build
# Same options as the server build (server-linux-build.sh), so the Go
# programs are built the same way
cmake -D CMAKE_BUILD_TYPE=RelWithDebInfo \
      -D PRODUCT_VERSION=${VERSION}-${BLD_NUM} \
      -D BUILD_ENTERPRISE=TRUE \
      -D CB_DEVELOPER_BUILD=True \
      -D CB_DOWNLOAD_JAVA=True \
      -D CB_DOWNLOAD_DEPS=1 \
      ..

header "Running govulncheck"
cmake --build . --target go-vulncheck --parallel ${CB_BUILD_PARALLELISM-4}

header "Importing into DefectDojo"
"${SCRIPT_DIR}/import_govulncheck.py" \
    --report-dir govulncheck \
    --product-type "${PRODUCT}" \
    --product "${PRODUCT}" \
    --version "${VERSION}"
