# Releasing

Releases are built by GitHub Actions from a tag. Nothing is built or uploaded by hand.

| Workflow | Runs on | Does |
|---|---|---|
| [`ci.yml`](../.github/workflows/ci.yml) | every push to `macos`, every pull request into it | hygiene checks, universal Debug and Release builds and the disk image, unit tests on arm64 and on x86_64 under Rosetta 2 |
| [`release.yml`](../.github/workflows/release.yml) | a pushed tag `v*` | checks the tag against `Mac/VERSION`, runs the unit tests on both slices, builds and packages the universal app, signs and notarizes it if the secrets exist, publishes the GitHub Release |
| [`retry.yml`](../.github/workflows/retry.yml) ("Retry without a runner") | after a failed run of the two above, or by hand with a run's id | starts jobs again that never got a runner |
| [`build.yml`](../.github/workflows/build.yml) ("macOS Build") | by hand only | upstream's own workflow: builds the console `7zz`, not the app |

The app-hosted tests (`Mac/scripts/test.sh -H`) and the XCUITest suites (`Mac/scripts/test.sh -u`)
do not run on GitHub: the hosted runner's GUI session is not one they can be trusted on, and the UI
tests need permissions granted by hand ([testing.md](testing.md#why-the-app-hosted-tests-do-not-run-on-github)).
Run both locally before a release.

## Cutting a release

From an up-to-date `macos` with a green CI run:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app
Mac/scripts/bump-version.sh minor          # or patch, major, X.Y.Z; see "Upstream" below for --upstream
$EDITOR CHANGELOG.md                       # fill in the new section, replace "unreleased" with the date
Mac/scripts/verify.sh                      # optional but recommended: every suite, including the UI tests
git commit -am "Version 2.3.0"
git tag -a v2.3.0 -m "Zipwerk 2.3.0"
git push origin macos v2.3.0
```

The tag must be `v` + `PORT_VERSION` from `Mac/VERSION`; the release workflow fails at once
otherwise.

What the release workflow then does:

1. **build** (macOS 26, Apple silicon, Xcode 26.6):
   - checks out the tag with full history: the build number (`CFBundleVersion`) is the commit count,
     as in a local build, so it is the same number on every machine;
   - fails unless the tag equals `v<PORT_VERSION>`, `UPSTREAM_VERSION` equals `MY_VERSION` in
     `C/7zVersion.h`, and `CHANGELOG.md` has a `## [<PORT_VERSION>]` section (`check-hygiene.sh`); it
     warns if that section still says *unreleased*;
   - runs `test.sh` (arm64) and `test.sh -A x86_64` (Rosetta);
   - signs with a Developer ID if one is configured (below), otherwise ad-hoc;
   - runs `package.sh`: universal Release, `Zipwerk-<port>.dmg`, checked and mounted;
     notarized and stapled if the notarization secrets exist;
   - writes `<dmg>.sha256` and the release notes (`Mac/scripts/release-notes.sh`).
2. **release**: creates the GitHub Release *Zipwerk &lt;port&gt;* on the tag,
   with the image and its `.sha256`. The body is the version's CHANGELOG section, then the install
   steps (with the *Open Anyway* steps while the build is not notarized) and the SHA-256. Re-running the job
   replaces the assets and the notes of the existing release.

**Dry run.** *Actions ▸ Release ▸ Run workflow* on a branch builds, tests and packages that commit
and uploads the disk image as a workflow artifact, and publishes nothing.

**If a release fails** after the tag is pushed: fix the cause on `macos`, delete the tag
(`git push origin :v2.3.0 && git tag -d v2.3.0`) and the draft or partial release if one was
created, then tag again.

## One-time setup on GitHub

### The repository

- Default branch `macos`, the only branch there; `main`, the mirror of upstream, is made locally
  ([upstream.md](upstream.md#what-the-port-changes-upstream)).
- *Settings ▸ Actions ▸ General*: allow GitHub Actions; workflow permissions *Read repository
  contents* (the default). The release job asks for `contents: write` for itself only.
- Optionally protect `macos` with the required checks *Hygiene (links, paths, icons, versions)*,
  *Build (universal Debug + Release, disk image)*, *Unit tests (arm64)* and *Unit tests (x86_64)*.
- Optionally protect tags `v*` (*Settings ▸ Rules ▸ Rulesets*) so only maintainers can push them.

### Signing and notarization (later, with an Apple Developer ID)

Until these secrets exist every release is ad-hoc signed, and users of the disk image need *Open
Anyway* after each install and update. Once the
secrets exist, the next tag is signed with the hardened runtime, notarized and stapled
automatically; the release notes then leave out the *Open Anyway* steps. Remember to update the
README's "First launch: Gatekeeper" section at the same time.

| Secret | Value |
|---|---|
| `MACOS_CERT_P12` | the *Developer ID Application* certificate with its private key, exported from Keychain Access as `.p12`, then `base64 -i cert.p12 \| pbcopy` |
| `MACOS_CERT_PASSWORD` | the password chosen at export |
| `APPLE_TEAM_ID` | the 10-character team ID (*developer.apple.com ▸ Account ▸ Membership*) |

and, for notarization, **either** an App Store Connect API key (preferred: not tied to a person's
Apple ID; *App Store Connect ▸ Users and Access ▸ Integrations ▸ Team Keys*, role *Developer*):

| Secret | Value |
|---|---|
| `APPLE_API_KEY_P8` | the contents of `AuthKey_XXXXXXXXXX.p8` |
| `APPLE_API_KEY_ID` | its key ID |
| `APPLE_API_ISSUER_ID` | the issuer ID shown above the keys |

**or** an Apple ID with an app-specific password (*account.apple.com ▸ Sign-In and Security ▸
App-Specific Passwords*):

| Secret | Value |
|---|---|
| `APPLE_ID` | the Apple ID e-mail |
| `APPLE_APP_PASSWORD` | the app-specific password |

The workflow imports the certificate into a temporary keychain, which it deletes at the end of the
job; nothing persists on the runner. A certificate without notarization secrets gives a signed but
not notarized image (a warning in the run). Locally the same is
`Mac/scripts/package.sh -i "Developer ID Application: …" -T TEAMID -p <notarytool profile>`
([building.md](building.md#signing-and-notarization)).

The signing path cannot be exercised until a certificate exists; do a dry run (*Run workflow*)
after adding the secrets and check the log for `signing: Developer ID Application: …` and
`ticket stapled`.

## Upstream: merging a new 7-Zip release

When upstream publishes, say, 7-Zip 26.07 after Zipwerk 2.2.0:

1. Merge it as [upstream.md](upstream.md) describes (`main` fast-forwards to upstream, a branch
   from `macos` merges `main`, conflicts only in the files the port changed).
2. Raise both versions in one go:

   ```sh
   Mac/scripts/bump-version.sh minor --upstream 26.07    # Zipwerk 2.3.0, based on 7-Zip 26.07
   ```

   A new engine is a minor release of the port at least; `VersionTests` and `check-hygiene.sh` fail
   until `UPSTREAM_VERSION` equals `MY_VERSION` in `C/7zVersion.h`.
3. Re-fetch the bundled assets for the new release (`Mac/scripts/fetch-assets.sh` with the new tag
   and hashes), regenerate `Mac/docs/upstream-patches.diff`, and note "Updated the engine to 7-Zip
   26.07" under *Changed* in the new CHANGELOG section.
4. Open a pull request into `macos`; when CI is green, merge it and cut the release as above. The
   image is then `Zipwerk-2.3.0.dmg`.

## Pinned actions and tools

- Actions are pinned by commit SHA with the tag in a comment (`actions/checkout@<sha>  # v7.0.1`): a
  tag can be moved by whoever controls the action's repository, a SHA cannot. Only GitHub's own
  `actions/*` are used; the release itself is created with the `gh` CLI on the runner, so no
  third-party code sees the write token. Dependabot (`.github/dependabot.yml`) proposes updates
  monthly, SHA and comment together.
- Xcode is pinned to 26.6 and XcodeGen to 2.46.0 (by SHA-256) in
  [`.github/actions/setup-toolchain`](../.github/actions/setup-toolchain/action.yml). When the
  runner image drops that Xcode, the job fails with the list of installed ones; change the default
  there.
- The runner is `macos-26` (Apple silicon). Its image has Rosetta 2, which the x86_64 unit tests use.
  The hygiene job, the retries and the publishing of a release run on `ubuntu-latest`.

## CI details

- **Compilation cache.** CI builds with Xcode's compilation caching
  (`COMPILATION_CACHE_ENABLE_CACHING=YES`) and keeps `CompilationCache.noindex` in the Actions cache.
  Entries are looked up by the hash of each compilation's exact inputs, so a restored cache cannot
  produce a stale object; DerivedData's build products, which Xcode trusts by file time, are not
  cached. `Mac/scripts/ci-trim-cache.sh` drops a cache over 2 GB so it starts afresh; to drop all
  of them, bump `CACHE_VERSION` in `ci.yml`. Releases never use the cache.
- **No runner.** GitHub is short of Macs at times. A job that none takes within about 15 minutes is
  cancelled ("The job was not acquired by Runner of type hosted"), and the run turns red although
  nothing is wrong. `retry.yml` then starts the failed jobs again up to four times: at once, then after
  10, 20 and 30 minutes (`Mac/scripts/ci-retry.sh`). It leaves a run alone when any job failed for
  another reason, when there is a newer run for the same branch, or a release when there is a newer
  tag. If that was not enough, *Re-run failed jobs* on the run's page starts them once, and `retry.yml`
  by hand up to four times more.
- **Hygiene** (`Mac/scripts/check-hygiene.sh`, runnable locally): no committed screenshots, no
  personal `/Users/<name>` paths, warnings-as-errors still set for every port target and no warning
  in the port's code in the build logs, `Mac/VERSION` consistent with the engine, a CHANGELOG section
  for the version. Next to it CI runs `check-links.sh`.
- **App-hosted tests** are not in CI: on the hosted runner's 1024 x 768 session they failed for
  reasons of the runner, not the app ([testing.md](testing.md#why-the-app-hosted-tests-do-not-run-on-github)).
  Run `Mac/scripts/test.sh -H` locally.
