# 0-claude

Scratch notes, research and prototypes from Claude Code sessions.
Lives on a side branch only. **Not for merging** into `main` or upstream.

| File | What |
|---|---|
| [`issue-371-get-dupes-dupe-id.md`](issue-371-get-dupes-dupe-id.md) | #371 thread summary, tidyverse alternatives, should/how to add a dupe group id, perf finding |
| [`issue-371-prototype.R`](issue-371-prototype.R) | Runnable prototype: patched `get_dupes()` + vctrs fast version, `identical()` checks, benchmark |
| [`draft-issue-get-dupes-speed.md`](draft-issue-get-dupes-speed.md) | Speed issue: upstream-ready draft text + fork MR plan |
| [`get-dupes-speed.patch`](get-dupes-speed.patch) | Verified patch for the speed fix (`git apply`) |
