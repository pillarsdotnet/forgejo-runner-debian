# `forgejo-runner-debian`

Independent Debian packaging for
[`forgejo-runner`](https://code.forgejo.org/forgejo/runner), the `Forgejo`
Actions runner.

**This is the package that gets the runner out of `/usr/local/bin`.**
`roles/forgejo` in `bobbalisa_public` used to fetch the upstream binary to
`/usr/local/bin/forgejo-runner` and pin its sha256 in Ansible, because the
only packaged runner available came from a third-party apt repository that
the estate wanted gone. This replaces both: the binary arrives as a package,
from this account's own registry, and `/usr/bin/forgejo-runner` is the
command that runs.

## It verifies upstream's signature, and it is the first package here that can

Upstream publishes a detached `.asc` for every release asset, signed by the
`Forgejo` release key. `debian/upstream/signing-key.asc` pins that key and
`debian/orig-source.sh` refuses any asset whose signature does not verify
against it, asserting the primary fingerprint
`EB114F5E6C0DC2BCDD183550A4B61A2DC5923710` rather than trusting whatever key
happens to be in the keyring.

That matters because the `.sha256` published beside each asset is nearly
worthless alone — anyone who can replace the binary on that host can replace
the digest next to it in the same breath. The sum is still checked, after the
signature, because it catches truncated downloads with a clearer message than
a signature mismatch gives.

Every other repack in this estate verifies a sum: `ruff`, `uv` and `yq-go` a
published one, `viu` and `jujutsu` one observed on first fetch. This one
verifies an attestation.

## No systemd unit, no runner user, no config

`roles/forgejo` templates `/etc/systemd/system/forgejo-runner.service`,
creates the `forgejo-runner` user and owns `/var/lib/forgejo-runner`. A unit
shipped at `/usr/lib/systemd/system/forgejo-runner.service` is shadowed by
the role's file, so the third-party package's copy was never the unit that
ran — measured on a runner host on 2026-12-03, where the active
`FragmentPath` was the role's.

Shipping one anyway would recreate that confusion: two files of the same
name, one inert, and a package upgrade able to touch a service it does not
define. The binary is this package's business; the service is the role's.

## `amd64` only

Every host in the estate that runs a runner is `amd64`. Upstream also
publishes `arm64`, and adding it is one more fetch in
`debian/orig-source.sh` plus an `Architecture` line — but an unused target is
a build that can rot unnoticed, so it waits for a host.

## Two upstream release lines

Upstream maintains `13.x` and `12.13.x` at once, and they leapfrog by
publication date: `13.3.0` landed 2026-12-01 and `12.13.3`, a backport to the
older series, 2026-12-02. This tracks `13.x`. A `uscan --report` naming a
`12.13.x` is not a downgrade to take.

## Building

```sh
debian/orig-source.sh 13.3.0   # fetch, verify the signature, make the orig
tar -xzf ../forgejo-runner_13.3.0.orig.tar.gz
dpkg-buildpackage -us -uc
```

The build checks the payload against `debian/upstream/binary-sha256`,
asserts that the binary reports the version `debian/changelog` claims — a
stale orig builds perfectly well under a new version number otherwise — and
runs `generate-config`, checking every section the daemon reads is present.

Two `lintian` complaints are expected and shared with the rest of the estate:
`bad-distribution-in-changes-file`, because `unstable` is the convention here
for packages that go to this registry rather than to Ubuntu, and
`vcs-field-uses-not-recommended-uri-format`, because the `Vcs-Git` field names
this instance's SSH port.
