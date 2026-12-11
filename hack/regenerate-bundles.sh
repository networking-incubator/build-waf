#!/usr/bin/env bash
#
# Regenerate every images/bundle* variant through hack/generate-bundle.sh,
# reusing each variant's own current operator image reference.
#
# The variants (images/bundle, images/bundle-ci, images/bundle-stage, ...)
# are identical except for which registry/digest the operator image points
# at - registry.redhat.io, the build registry, registry.stage.redhat.io.
# generate-bundle.sh takes that image as a required argument, so picking up
# an overlay or template change (like a new required API, a new label) in
# all variants means re-running it once per variant with the right image -
# this script does that by reading each variant's own CSV for the image it
# already carries, instead of requiring them to be typed in by hand.
#
# version, channel and replaces are expected to be the same across variants
# (only the image registry differs); this script checks that and fails
# rather than silently generating variants with mismatched metadata. Pass
# --version/--channel/--replaces to override all variants at once, e.g. for
# an actual version bump - but note the operator image for each variant is
# always re-extracted from that variant's own current CSV, never from a
# flag, since this script has no way to know a new per-registry digest.
#
# Usage:
#   hack/regenerate-bundles.sh
#   hack/regenerate-bundles.sh --version 0.7.1 --channel dev-preview-1
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GENERATE="${REPO_ROOT}/hack/generate-bundle.sh"

VERSION_OVERRIDE=""
CHANNEL_OVERRIDE=""
REPLACES_OVERRIDE=""
REPLACES_OVERRIDE_SET=0

die() { echo "error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)  VERSION_OVERRIDE="$2"; shift 2 ;;
        --channel)  CHANNEL_OVERRIDE="$2"; shift 2 ;;
        --replaces) REPLACES_OVERRIDE="$2"; REPLACES_OVERRIDE_SET=1; shift 2 ;;
        *) die "unknown argument: $1" ;;
    esac
done

for tool in yq "${GENERATE}"; do
    command -v "${tool}" >/dev/null 2>&1 || [[ -x "${tool}" ]] || die "${tool} not found"
done

# Discover variants rather than hardcoding names, so a future images/bundle-*
# addition is picked up without editing this script.
mapfile -t VARIANT_DIRS < <(find "${REPO_ROOT}/images" -maxdepth 1 -type d -name 'bundle*' | sort)
[[ "${#VARIANT_DIRS[@]}" -gt 0 ]] || die "no images/bundle* variants found"

CONSENSUS_VERSION=""
CONSENSUS_CHANNEL=""

for dir in "${VARIANT_DIRS[@]}"; do
    name="$(basename "${dir}")"
    csv="$(find "${dir}/manifests" -maxdepth 1 -iname '*.clusterserviceversion.yaml' 2>/dev/null | head -1)"
    [[ -n "${csv}" ]] || die "${name}: no *.clusterserviceversion.yaml under manifests/"

    version="$(yq '.spec.version' "${csv}")"
    channel="$(yq '.annotations."operators.operatorframework.io.bundle.channel.default.v1"' \
        "${dir}/metadata/annotations.yaml")"
    replaces="$(yq '.spec.replaces // ""' "${csv}")"
    image="$(yq '.spec.relatedImages[] | select(.name == "waf-operator") | .image' "${csv}")"

    [[ -n "${version}" && "${version}" != "null" ]] || die "${name}: could not read spec.version"
    [[ -n "${channel}" && "${channel}" != "null" ]] || die "${name}: could not read default channel"
    [[ -n "${image}" && "${image}" != "null" ]] || die "${name}: no relatedImages entry named waf-operator"

    if [[ -z "${CONSENSUS_VERSION}" ]]; then
        CONSENSUS_VERSION="${version}"
        CONSENSUS_CHANNEL="${channel}"
    else
        [[ "${version}" == "${CONSENSUS_VERSION}" ]] || \
            die "${name}: version ${version} disagrees with ${CONSENSUS_VERSION} seen in an earlier variant"
        [[ "${channel}" == "${CONSENSUS_CHANNEL}" ]] || \
            die "${name}: channel ${channel} disagrees with ${CONSENSUS_CHANNEL} seen in an earlier variant"
    fi

    effective_version="${VERSION_OVERRIDE:-${version}}"
    effective_channel="${CHANNEL_OVERRIDE:-${channel}}"
    if [[ "${REPLACES_OVERRIDE_SET}" -eq 1 ]]; then
        effective_replaces="${REPLACES_OVERRIDE}"
    else
        effective_replaces="${replaces}"
    fi

    echo "== ${name}: version=${effective_version} channel=${effective_channel} image=${image} =="
    "${GENERATE}" \
        --version "${effective_version}" \
        --channel "${effective_channel}" \
        --operator-image "${image}" \
        ${effective_replaces:+--replaces "${effective_replaces}"} \
        --out-dir "images/${name}"
done

echo
echo "Regenerated: ${VARIANT_DIRS[*]##*/}"
echo "Review the diffs and commit."
