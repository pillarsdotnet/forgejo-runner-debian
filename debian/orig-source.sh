#!/bin/bash
# Clone upstream at the pinned commit, vendor its modules, and assemble the
# orig tarball dpkg-buildpackage expects.
#
# THE COMMIT IS THE AUTHORITY, not the tag. debian/upstream-source records
# both; this checks that the tag still points where it did, and refuses if it
# does not rather than quietly building something else. A tag can be moved;
# that is the whole reason the commit is written down.
#
# THE MODULES ARE VENDORED INTO THE ORIG, which is what lets debian/rules
# build with no network at all. Without it the build would resolve a
# dependency graph from the proxy at build time, so the package would differ
# between builds and could not be built in an isolated chroot.
#
# THE PATCHES ARE NOT APPLIED HERE. The orig tarball is upstream's tree plus
# vendor/, and nothing of this estate's. dpkg-source applies debian/patches
# at unpack time, which is what keeps the change visible as a change.
#
# Usage: debian/orig-source.sh [upstream-version]
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
pin() { sed -n "s/^$1 //p" "$here/upstream-source" | head -1; }

url="$(pin url)"
ref="$(pin ref)"
commit="$(pin commit)"
version="${1:-$(pin upstream)}"

[ -n "$url" ] && [ -n "$ref" ] && [ -n "$commit" ] && [ -n "$version" ] || {
    echo "debian/upstream-source is missing a field" >&2
    exit 1
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

echo "cloning $url at $ref" >&2
git -c advice.detachedHead=false clone --quiet --depth 1 \
    --branch "${ref#refs/tags/}" "$url" "$work/src"

got="$(git -C "$work/src" rev-parse HEAD)"
if [ "$got" != "$commit" ]; then
    echo "$ref is $got, but debian/upstream-source pins $commit" >&2
    echo "the tag moved, or the pin is wrong: resolve it by hand" >&2
    exit 1
fi
echo "commit verified: $got" >&2

# SECURITY BUMPS BEFORE VENDORING, so the vendored tree carries the fixed
# versions. See debian/module-security-bumps for why they live there rather
# than in a quilt patch.
bumps="$here/module-security-bumps"
if [ -s "$bumps" ]; then
    while read -r spec; do
        case "$spec" in ''|\#*) continue ;; esac
        module="${spec%@*}"
        want="${spec##*@}"
        have="$(cd "$work/src" && go list -m -f '{{.Version}}' "$module" 2>/dev/null || true)"
        if [ -n "$have" ] && [ "$have" = "$(printf '%s\n%s\n' "$have" "$want" \
                | sort -V | tail -1)" ] && [ "$have" != "$want" ]; then
            # UPSTREAM HAS MOVED PAST THE BUMP. Applying it would be a
            # downgrade and would reintroduce whatever it was fixing, so
            # stop and make a person delete the line.
            echo "upstream already has $module $have, above the pinned $want" >&2
            echo "delete that line from debian/module-security-bumps" >&2
            exit 1
        fi
        echo "bumping $spec" >&2
        ( cd "$work/src" && go get "$spec" )
    done < "$bumps"
    ( cd "$work/src" && go mod tidy )
fi

# Vendor with the proxy still reachable - this is the one step that needs
# the network, and it happens here rather than at build time.
echo "vendoring the module graph" >&2
( cd "$work/src" && go mod vendor )

# The git metadata is not shipped: it is large, it is not source, and the
# commit it would record is already pinned in debian/upstream-source.
rm -rf "$work/src/.git"

out="$here/../../forgejo-runner_${version}.orig.tar.gz"
tar --create --gzip --file "$out" \
    --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@$(git -C "$here/.." log -1 --format=%ct 2>/dev/null || echo 0)" \
    --transform="s,^src,forgejo-runner-${version}," \
    --directory="$work" src

echo "wrote $out" >&2
sha256sum "$out" >&2
