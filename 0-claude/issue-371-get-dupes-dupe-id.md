# Issue #371: `get_dupes()` dupe group id column

Research notes, 2026-12-01. Not for merging.
Issue: <https://github.com/sfirke/janitor/issues/371>
Prototype + checks: [`issue-371-prototype.R`](issue-371-prototype.R)

## TL;DR

- **Ask:** `get_dupes()` adds a column numbering each duplicate set (1, 2, 3…).
- **Status:** open since 2020-04-30, label `seeking comments`. Owner said "I like this idea!" No PR ever opened.
- **Today:** dplyr ≥ 1.1.0 does it in 1 line after `get_dupes()`: `mutate(dupe_id = consecutive_id(cyl, gear))`. But that line breaks on grouped input (see gotchas).
- **Worth adding?** Yes. Opt-in arg, ~4 lines + tests + NEWS. Small, low-risk PR.
- **Bonus find:** `get_dupes()` is slow on high-cardinality keys (ID columns): 12.5 s on 2M rows. A vctrs count gets 0.3 s with identical output. Separate PR.

## Thread summary

| Date | Who | Role | Gist |
|---|---|---|---|
| 2020-04-30 | jeffmun | user | Opens issue. Uses `get_dupes()` a lot; wants a `dupe_group`/`dupe_index` column. Hand-rolls it with `data.table::frank(ties.method = "dense")`. |
| 2020-04-30 | sfirke | **Owner** | Adds `seeking comments` label. "I like this idea!", thinks it's easy. Suggests `dplyr::group_indices`, wants perf tested. **No data.table dependency.** Asks others for thoughts on implementation and behaviour. |
| 2020-04-30 | jzadra | Contributor (wrote the tidyselect + grouped fixes, #328/#345) | Agrees, near-zero perf cost. Wants it **opt-in**: `add_dupe_index = FALSE`, since most users don't need it. Posts a full modified `get_dupes()` (row number on the counts table). No PR: their git setup was broken. |
| 2022-02-04 | higgi13425 | user | +1. Also suggests `keep_first_dupe()`. |
| 2022-02-04 | jzadra | Contributor | Just pipe to `distinct()`. |
| 2022-02-04 | higgi13425 | user | "Doh, you are absolutely right." |

- Silent since Feb 2022. One 👍 on the issue (yours).
- Open questions never answered: default on or opt-in, column name, implementation.
- Related, all closed: #493/#511 (sort by `desc(dupe_count)`, merged Jan 2023; this makes an id trivial), #163 (refactor to `add_count`), #485 `is_dupes()` (not planned), #18 `get_not_dupes()` (closed not planned 2026-11-20).
- Timing: upstream is active. Last commit 2026-11-29 (#601), and old issues were being triaged in Nov 2026. Good moment for a PR.

## Can the tidyverse already do it?

Yes, post-hoc. Checked with dplyr 1.2.1, janitor 2.2.1.

```r
# 1. Best: consecutive_id() (dplyr >= 1.1.0). Works because get_dupes() output
#    is sorted by desc(dupe_count) then the key vars -> each combo is one run.
mtcars |> get_dupes(cyl, gear) |> mutate(dupe_id = consecutive_id(cyl, gear), .after = dupe_count)

# 2. Your mutate(.by) idea: works, same ids here (.by keeps order of first appearance)
mtcars |> get_dupes(cyl, gear) |> mutate(dupe_id = cur_group_id(), .by = c(cyl, gear))
#    But group_by(cyl, gear) |> mutate(cur_group_id()) numbers by sorted keys, not by dupe_count order.

# 3. Reuse a tidyselect spec with pick()
mtcars |> get_dupes(starts_with("cy"), gear) |> mutate(dupe_id = consecutive_id(pick(starts_with("cy"), gear)))

# 4. Pure dplyr, no janitor
mtcars |>
  mutate(dupe_count = n(), .by = c(cyl, gear)) |>
  filter(dupe_count > 1) |>
  arrange(desc(dupe_count), cyl, gear) |>
  mutate(dupe_id = consecutive_id(cyl, gear))
```

On 2M rows (~1.9M key combos): `consecutive_id()` 0.01 s vs `cur_group_id()` + `.by` 3.3 s. Use `consecutive_id()`.

NA keys: `NA`, `NaN` each get their own id in all three approaches (vctrs treats `NA == NA`). Same as `get_dupes()` detection.

### Gotchas that argue for building it in

1. **Grouped input → wrong ids.** `get_dupes()` ignores groups for detection but returns the data regrouped. A post-hoc `mutate(consecutive_id(...))` then runs per group, so ids restart at 1 in each group. You must `ungroup()` first.
2. **Spec repeated.** You type the key vars twice. With `get_dupes()` (no vars = all columns), you'd need `pick(-dupe_count)`. Not DRY.
3. **Order dependency.** `consecutive_id()` is only right because of the #493 sort. Inside the function that is guaranteed; outside, any `arrange()` in between breaks it silently.

## Should janitor add it? My take: yes

- **For:** owner already liked it. Fits the stated purpose ("hunting duplicate records"). Common need: join the id back, `filter(dupe_id == 3)`, nest/inspect one dupe set at a time. The grouped-input gotcha is a real trap.
- **Against:** a one-liner since dplyr 1.1.0 (didn't exist in 2020). Every arg is API to maintain. Fair counterpoint; I'd still add it, the cost is tiny.
- **Must be opt-in.** A new default column breaks `select(-dupe_count)`, snapshot tests and `identical()` checks downstream. jzadra said the same.

## How easy? Very. ~4 lines

`get_dupes()` already wraps `add_count()` → `filter()` → `select()` → `arrange()`. Add one step after `arrange()` and **before** regrouping:

```r
get_dupes <- function(dat, ..., dupe_id = FALSE) {
  # ... unchanged ...
  dupes <- dat %>%
    dplyr::add_count(!!!nms, name = "dupe_count") %>%
    dplyr::filter(dupe_count > 1) %>%
    dplyr::select(!!!nms, dupe_count, dplyr::everything()) %>%
    dplyr::arrange(dplyr::desc(dupe_count), !!!nms)

  if (dupe_id) {
    dupes <- dupes %>%
      dplyr::mutate(dupe_id = dplyr::consecutive_id(!!!nms), .after = dupe_count)
  }
  # ... message, then regroup (must stay AFTER the id) ...
}
```

PR checklist:

- `DESCRIPTION`: `dplyr (>= 1.1.0)` (now `>= 1.0.0`; 1.1.0 is from Jan 2023). Or use `vctrs::vec_identify_runs()` and keep the old floor; that's what `consecutive_id()` calls.
- `@param dupe_id`, update `@return`, an example, `devtools::document()`.
- Tests: basic ids; grouped input (ids span groups); no dupes (0-row, integer col); all-columns call; NA keys; tidyselect spec.
- `NEWS.md` bullet crediting #371, jeffmun, jzadra.
- Prototype `get_dupes_id()` in the R file passes `identical()` vs `janitor::get_dupes()` on 8 cases with `dupe_id = FALSE`.

### Design choices to settle with sfirke (comment on the issue first)

- **Arg/column name.** Issue: `dupe_group` / `dupe_index`. jzadra: arg `add_dupe_index`, column `dupe_group`. I'd go `dupe_id` for both: matches dplyr (`cur_group_id()`, `consecutive_id()`) and the `dupe_count` prefix. Alternative: dplyr-style `name = NULL` (string = add column with that name).
- **Numbering order.** Output order (biggest dupe set = 1). Follows from the #493 sort. Not key order.
- **Position.** Right after `dupe_count`.

## Bonus: get_dupes() is slow on ID-like keys

Found while benchmarking. 2M rows, key `(a, b)` with ~1.9M distinct combos, i.e. the classic "is `person_id` unique?" check:

| Version | Time |
|---|---|
| `janitor::get_dupes(big, a, b)` | 12.5 s |
| `mutate(n(), .by)` instead of `add_count()` | 10.2 s |
| `vctrs::vec_group_id()` + `tabulate()` | **0.3 s** (whole function) |

- Why: `add_count()` evaluates `n()` once per group, i.e. ~1.9M R-level evaluations. Fine for `cyl`/`gear`, painful for IDs. At StatCan scale (20M-row files, ID checks) that's minutes.
- Fix (`get_dupes_fast()` in the prototype): count with `gid <- vctrs::vec_group_id(dat[var_names]); tabulate(gid, attr(gid, "n"))[gid]`. Output `identical()` to current on all 8 cases.
- Needs `vctrs` in Imports. dplyr already hard-imports vctrs, so no new install.
- One subtlety: `add_count()` drops data.frame row names, `mutate()` keeps them. The prototype sets `rownames(dat) <- NULL` to match. (Keeping them, e.g. mtcars car names, might be nicer, but that's a behaviour change.)
- Separate issue + PR. Easy to justify with a benchmark.

## Side find: no database support

`get_dupes()` on a dbplyr/duckdb lazy table errors (`if (nrow(dupes) == 0)` gets `NA`). Not documented as supported, so not a bug per se. A vctrs rewrite wouldn't lose anything here.

## Next steps (pick one, good enough)

1. Comment on #371: propose `dupe_id = FALSE` opt-in, name, ordering; offer a PR. Wait for sfirke's 👍 on the name.
2. PR from this fork: patch + tests + NEWS.
3. Later: perf issue with the benchmark table, then PR.
