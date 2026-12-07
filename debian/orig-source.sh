#!/bin/bash
# Fetch the upstream release binary, verify UPSTREAM'S SIGNATURE over it, and
# assemble the orig tarball dpkg-buildpackage expects.
#
# THE SIGNATURE IS THE POINT, and it is why this script is longer than the
# other repacks' in this estate. Upstream publishes "<asset>.sha256" beside
# every asset, and that file is nearly worthless on its own: anyone able to
# replace the binary on that host can replace the sum next to it in the same
# breath. The same reasoning is already written down in this estate - see
# bobbalisa_public's lint workflow, at the step that installs shellcheck: "one
# fetched from the same place as the file proves nothing".
#
# What upstream ALSO publishes is "<asset>.asc", an OpenPGP signature made by
# the Forgejo release key. That key is pinned in debian/upstream/signing-key.asc
# and the primary fingerprint is asserted below, so a forged asset has to be
# signed by a key this repository already carries rather than merely
# accompanied by a matching digest. This is strictly stronger than the viu and
# jujutsu packages next door, which verify sums observed on first fetch, and
# stronger than ruff, uv and yq-go, which verify a published sum.
#
# THE SUM IS STILL CHECKED, after the signature and not instead of it. Once the
# signature is good the sum adds nothing about authenticity, but it costs
# nothing and it catches the dull failures - a truncated download, a proxy
# serving a stale body - with a clearer message than a signature mismatch
# would give.
#
# THE ASSET IS RENAMED on its way into the tarball, from
# "forgejo-runner-<version>-linux-amd64" to "forgejo-runner-linux-amd64".
# Upstream puts the version in the filename; carrying that into the orig would
# force debian/rules to interpolate the version into every path it touches,
# for no gain. The version is already in the tarball's name and in
# debian/changelog.
#
# Usage: debian/orig-source.sh <upstream-version>   e.g. "13.3.0"
set -euo pipefail

version="${1:?usage: $0 <upstream-version>}"
here="$(cd "$(dirname "$0")" && pwd)"

asset="forgejo-runner-${version}-linux-amd64"
staged="forgejo-runner-linux-amd64"
base="https://code.forgejo.org/forgejo/runner/releases/download/v${version}"

# The Forgejo release key's PRIMARY fingerprint. The signature is made by the
# EdDSA signing subkey 3BF4E813F84812411DA01E5BC4186DF66F4B6750, which gpg
# reports under this primary; asserting the primary rather than the subkey
# survives a routine subkey rotation, which is what subkeys are for.
primary="EB114F5E6C0DC2BCDD183550A4B61A2DC5923710"

work="$(mktemp -d)"
cleanup() {
    # gpg-agent holds the throwaway GNUPGHOME open, and "rm -rf" under it
    # races the agent's own socket teardown.
    GNUPGHOME="$work/gnupg" gpgconf --kill all 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT

cd "$work"
for f in "$asset" "${asset}.sha256" "${asset}.asc"; do
    echo "fetching $f" >&2
    curl -fsSL --max-time 300 -o "$f" "${base}/${f}"
done

export GNUPGHOME="$work/gnupg"
mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"
gpg --quiet --batch --import "$here/upstream/signing-key.asc"

echo "verifying upstream's OpenPGP signature" >&2
# --status-fd, not the human-readable output: "Good signature" on stderr is a
# message, while GOODSIG/VALIDSIG on the status fd is an interface, and the
# fingerprint has to be read rather than trusted to be the pinned one. A
# keyring holding only the pinned key already constrains this, but asserting
# the fingerprint says so in the open and survives someone adding a key.
if ! gpg --batch --status-fd 3 --verify "${asset}.asc" "$asset" 3>status.txt 2>gpg.err; then
    echo "REFUSING: the signature over $asset did not verify." >&2
    sed 's/^/  /' gpg.err >&2
    exit 1
fi
if ! grep -q "^\[GNUPG:\] VALIDSIG .*${primary}" status.txt; then
    echo "REFUSING: $asset is signed, but not by the pinned Forgejo release key." >&2
    echo "Expected primary fingerprint $primary; gpg reported:" >&2
    grep '^\[GNUPG:\] VALIDSIG' status.txt | sed 's/^/  /' >&2
    exit 1
fi
echo "  good signature from the pinned Forgejo release key" >&2

echo "verifying upstream's published SHA-256" >&2
sha256sum --check --strict "${asset}.sha256"

# Upstream's own line, kept verbatim and naming the asset as upstream names
# it: this is the record of what was attested, not of what was packaged.
cp "${asset}.sha256" "$here/upstream/checksums"

mv "$asset" "$staged"
# The sum the BUILD checks, after dpkg-source has unpacked the orig and the
# tarball itself is long gone.
sha256sum "$staged" > "$here/upstream/binary-sha256"

tar --sort=name --owner=root:0 --group=root:0 --mtime="@0" \
    -czf "$here/../../forgejo-runner_${version}.orig.tar.gz" "$staged"
echo "wrote ../forgejo-runner_${version}.orig.tar.gz" >&2
