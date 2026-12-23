# `ai/` — specification, API notes and history

Most of the macOS app was written by AI agents (Claude Code) under the direction of the maintainer. This
folder holds what they worked from and what they wrote down. To build or use the app you need none of it;
the contributor docs are in [`../docs/`](../docs/), and where they or [`CLAUDE.md`](../CLAUDE.md) differ
from a file here, they apply.

## In use: keep correct

| File | What it is |
|---|---|
| [`01-fm-feature-inventory.md`](01-fm-feature-inventory.md) | what the Windows File Manager does: menus, panels, keys, settings |
| [`01b-fm-dialogs-settings.md`](01b-fm-dialogs-settings.md) | every Windows dialog and control |
| [`02-engine-api.md`](02-engine-api.md) | the engine's interfaces and source files |
| [`03-shell-integration-inventory.md`](03-shell-integration-inventory.md) | the Explorer integration; its §6 is the early proposal for macOS |
| [`requests.md`](requests.md) | corrections that outrank the inventories, then the old requests between agents |
| [`test-support-contract.md`](test-support-contract.md) | environment variables and the reset URL for tests |
| [`api/`](api/) | what each part of the app offers to the others |

The inventories are the default where nothing else is decided
([PRINCIPLES.md](../docs/PRINCIPLES.md#a-mac-app-of-its-own-with-7-zip-as-the-measure-for-archives)).
Code comments cite them as `01 §3.7`, `01b §4.19`, `03 §2.6`: **never renumber a section**. They were
written from 7-Zip 26.03 and read against 26.06 in December 2026; a line number may still be the old
one. A change to a part of the app updates its note in `api/`.

## History: leave as it is

| Folder | What it is |
|---|---|
| [`reports/`](reports/) | one report per piece of work: what was built, measured and left. It describes the code of that day; code comments cite some for a measurement or a cause |
| [`history/`](history/README.md) | the old plans, checklists and hand-over notes |

These files keep the old name (*7-Zip for macOS*), the old bundle identifiers
(`com.yrambler2001.7zip…`) and the old URL scheme (`sevenzip://`). Steps and open items in them are not
instructions.

## How the port was built

One orchestrator session split the work into *scopes* (panel, extract, compress, finder, …). An agent
worked on each in a git worktree of its own (`mac/<scope>`), wrote a report and, where others needed it, an
API note; the orchestrator merged. The inventories were written from the Windows sources first. Later
scopes ran 7zFM on a Windows machine and measured the Mac app against it; the captures were removed before
publication, the reports keep the numbers. Commits made by an agent carry the prefix `mac(<scope>): ` and
a `Co-Authored-By` line, older ones a `Claude-Session` line too.
