# Workflow

How the maintainer and the coding agents work together on Zipwerk. Build, test and release
commands are in [building.md](building.md), [testing.md](testing.md) and
[releasing.md](releasing.md); this file says when and with whose consent they run. Code rules are
in [PRINCIPLES.md](PRINCIPLES.md), decisions in [DECISIONS.md](DECISIONS.md).

## Language

The maintainer writes in German; answer in German. Code, comments, commit messages and the files
in this repository are in English.

## Branches and commits

As in [CLAUDE.md](../CLAUDE.md#commits): one scope per branch `mac/<scope>`, usually in a worktree
under `.worktrees/`, message prefix `mac(<scope>): `. Agents never merge, rebase or switch
branches unless the maintainer says so.

## A review after every commit

After every commit, feature and merge commits alike, a review of that commit runs before the next
step, a merge or a report of "done": `/code-review`, or a fresh subagent that gets only the diff
and [CLAUDE.md](../CLAUDE.md), not the author's reasoning.

Every finding is fixed, small ones included, without asking first: "Bitte immer alles beheben"
(2026-12-06). The fix is committed and reviewed in turn. Then the maintainer hears what was found
and fixed. Only a finding that contradicts one of the maintainer's decisions
([DECISIONS.md](DECISIONS.md)) is reported instead of changed.

Why: the rule had been skipped for five branches once, and the maintainer then found a bug by
hand (long paths made the password dialog far too wide).

## Tests that take over the screen: ask first

`test.sh -H`, `-u`, `-a`/`--all`, `-s`, `-o`/`-t` aimed at an app-hosted or UI class, and
`Mac/scripts/showcase.sh` open windows on the maintainer's Mac (the `-u` suites also send real
clicks and keys). Ask before starting one, and say how long it takes. Plain `test.sh` (unit tests,
no app) needs no asking.

Why: on 2026-12-13 an app-hosted run started without notice disturbed the maintainer at work
("Er stört mich gerade beim arbeiten").

What we know:

- `test.sh -H` takes about 8 minutes (2026-12-22, 424 tests; computed from a run of 12.5 minutes and
  the three sweeps made faster since) and also runs with the screen locked (2026-12-13: all passed;
  3 tests skipped because the test app could not become frontmost: two Quick Look tests and one
  `SelColorsTests` test). Since then `GModeTests.testWarmCommandDialogStandsAloneAndLeavesTheWindowsAlone`
  should skip there too, after its other checks (from the code, not measured). Fine for a break;
  rerun those four unlocked when they matter.
- A dialog shown as a sheet costs a test 0.5 s of animation that nothing turns off. A sweep over
  many dialogs or languages that checks only their content passes `asSheet: false` to
  `ModalProbe.present`.
- `xcodebuild` can stay up long after its last test (2026-12-22: nearly four hours, cause unknown).
  `test.sh` stops it after two silent minutes and takes the result from the log. A run that takes
  much longer than expected is looked at, not waited for.
- `test.sh -u` needs the maintainer away from keyboard and mouse but the screen unlocked; it can
  stop at "System authentication is running" until someone is at the Mac.

Things only the maintainer can check (how Finder's sidebar looks, a menu on a real external disk):
ask them to look, with the build installed. Agents do not drive Finder or take screenshots of
the desktop.

## Installing a build

`/Applications/Zipwerk.app` is the maintainer's working copy. Replace it only when asked, and not
while Zipwerk is running (ask first). After installing, register it with Launch Services and the
Finder extension with `pluginkit`.

Old test builds in `.worktrees/*/Mac/build` share the app's bundle ID and can turn up in Finder's
*Open With* menu. Remove such an entry with `lsregister -u <path to the .app>`; it deletes no file.

## Pushing and releasing

- Push and release only on the maintainer's explicit word, every time. "Push" means push; it is
  not a release. An approval covers what was asked, not the next commit.
- The project's repository is [github.com/eggi36/zipwerk](https://github.com/eggi36/zipwerk).
  The original port, yrambler2001/7zip-macos, is someone else's: never push there. The examples in
  [releasing.md](releasing.md) and [building.md](building.md) say `origin`; use whichever remote points
  to the project's repository in your clone.
- Before a push the full app-hosted run (`test.sh -H`) should be green, when the maintainer has
  agreed to it. A release follows [releasing.md](releasing.md): CI green first, then the version
  commit (reviewed), then the tag; check the published release and its checksum afterwards.

## Notes for later

When the maintainer says "für später", record it under
[DECISIONS.md → Open questions](DECISIONS.md#open-questions), not only in an agent's local memory.

## Where knowledge goes

An agent's own memory is local to one Mac and is lost with it. Durable knowledge goes into this
repository, at once:

| Kind | Where |
|---|---|
| A rule for writing code | [PRINCIPLES.md](PRINCIPLES.md), one line in [CLAUDE.md](../CLAUDE.md) |
| A decision of the maintainer (what, when, why) | [DECISIONS.md](DECISIONS.md) |
| How we work together | this file |
| A correction to an inventory | the inventory under [`ai/`](../ai/README.md) itself |

The local memory then only points to the place in the repository. Personal or private details
(names, e-mail addresses, home paths, machine and disk names, passwords, keys) never go into the
repository: it is public.
