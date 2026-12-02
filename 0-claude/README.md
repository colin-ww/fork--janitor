# 0-claude

Scratch notes, research and prototypes from Claude Code sessions.
Lives on a side branch only. **Not for merging** into `main` or upstream.

| File | What |
|---|---|
| [`issue-371-get-dupes-dupe-id.md`](issue-371-get-dupes-dupe-id.md) | #371 thread summary, tidyverse alternatives, should/how to add a dupe group id, perf finding |
| [`issue-371-prototype.R`](issue-371-prototype.R) | Runnable prototype: patched `get_dupes()` + vctrs fast version, `identical()` checks, benchmark |
| [`draft-issue-get-dupes-speed.md`](draft-issue-get-dupes-speed.md) | Speed issue: upstream-ready draft text + fork MR plan |
| [`get-dupes-speed.patch`](get-dupes-speed.patch) | Verified patch for the speed fix (`git apply`) |
| [`clean-names-speed.patch`](clean-names-speed.patch) | `make_clean_names()` ~13x faster: skip redundant snakecase transliteration (see #6) |

## Fork issues

| # | What |
|---|---|
| [#2](https://github.com/colin-ww/fork--janitor/issues/2) | `get_dupes()` speed: upstream draft + MR spec |
| [#3](https://github.com/colin-ww/fork--janitor/issues/3) | TODO: janitor speed in general, backends, vctrs |
| [#4](https://github.com/colin-ww/fork--janitor/issues/4) | Idea: fast-backend companion pkg ("dtplyr_extra") |
| [#5](https://github.com/colin-ww/fork--janitor/issues/5) | Idea: variable types header in tabyl print |
| [#6](https://github.com/colin-ww/fork--janitor/issues/6) | `make_clean_names()` / `clean_names()` ~13x faster (patch ready) |
| [#7](https://github.com/colin-ww/fork--janitor/issues/7) | Link: tabyl2 repo |
| [#8](https://github.com/colin-ww/fork--janitor/issues/8) | Lazy inputs (dtplyr/dbplyr): `collect()` or stay lazy; duckplyr-friendly verbs |

Related repo: [colin-ww/tabyl2](https://github.com/colin-ww/tabyl2) (tabyl redesign; private). Its issues #2 (print row/col cap) and #3 (link here).

Upstream: [#371](https://github.com/sfirke/janitor/issues/371) dupe group id (notes in `issue-371-get-dupes-dupe-id.md`).
