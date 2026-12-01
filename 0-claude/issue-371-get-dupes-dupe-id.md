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

1. **Grouped input → wrong ids.** Details in the next section. Short version: you must `ungroup()` first, and nothing warns you.
2. **Spec repeated.** You type the key vars twice. With `get_dupes()` (no vars = all columns), you'd need `pick(-dupe_count)`. Not DRY.
3. **Order dependency.** `consecutive_id()` is only right because of the #493 sort. Inside the function that is guaranteed; outside, any `arrange()` in between breaks it silently.

### The grouped-input trap, step by step

What `get_dupes()` does with a grouped data frame:

1. Saves the groups, `ungroup()`s.
2. Finds dupes over **all** rows (groups ignored on purpose; it says so in a once-per-session message, interactive only).
3. **Regroups** the output, so your structure is preserved.

Step 3 is the trap. Any `mutate()` you run next runs **once per group**. `consecutive_id()` then starts at 1 in each group.

Example: survey responses grouped by province, checking for duplicate respondent IDs. `102` shows up in both AB and BC, a cross-province dupe:

```r
resp <- tibble(
  prov    = c("AB", "AB", "AB", "BC", "BC", "BC"),
  resp_id = c(101, 101, 102, 102, 201, 201)
) |> group_by(prov)

resp |> get_dupes(resp_id) |> mutate(dupe_id = consecutive_id(resp_id))
#>   resp_id dupe_count prov  dupe_id
#> 1     101          2 AB          1
#> 2     101          2 AB          1
#> 3     102          2 AB          2   <- same dupe set ...
#> 4     102          2 BC          1   <- ... two different ids
#> 5     201          2 BC          2   <- different set, same id as 102 in AB
#> 6     201          2 BC          2
```

Both failure modes at once:

- **One dupe set, two ids:** `102` is id 2 in AB and id 1 in BC.
- **Two dupe sets, one id:** `101` (AB) and `102` (BC) are both id 1. `filter(dupe_id == 1)` returns both.

And no error or warning. Cross-group dupes are exactly the ones you most want to catch.

Right answer: ids `1, 1, 2, 2, 3, 3`.

**Post-hoc fix: yes, just `ungroup()` first.** Regroup after if you need it:

```r
resp |>
  get_dupes(resp_id) |>
  ungroup() |>
  mutate(dupe_id = consecutive_id(resp_id), .after = dupe_count) |>
  group_by(prov)  # only if you want the grouping back
```

(`mutate(.by = ...)` won't help: dplyr errors if you use `.by` on already-grouped data.)

Built in, `get_dupes(resp_id, dupe_id = TRUE)` gets it right with no extra step, because the id is added between steps 2 and 3, while still ungrouped.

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

- **Arg/column name.** See "Naming" below.
- **Numbering order.** Output order (biggest dupe set = 1). Follows from the #493 sort. Not key order.
- **Position.** Right after `dupe_count`.

### Naming: why `dupe_id`?

Candidates so far: `dupe_group`, `dupe_index` (issue), arg `add_dupe_index` + column `dupe_group` (jzadra).

- **Yes, partly to match dplyr.** `cur_group_id()`, `consecutive_id()`, `vctrs::vec_group_id()` all return "which group/run is this row in" as an integer. For tidyverse users, `_id` already means that.
- **`dupe_` prefix** matches `dupe_count`. The two columns sort/select together (`starts_with("dupe_")`).
- **Against `dupe_id`:** could be misread as "id of a duplicate row" (row-level), not "id of the dupe set". `dupe_group` says "group" outright. `dupe_group_id` is the clearest but long.
- **Against `dupe_index`:** "index" usually means a row position (1..n), so it's the most ambiguous.
- **Arg:** same name as the column, logical: `get_dupes(df, id, dupe_id = TRUE)`. Reads well and is easy to remember. dplyr-style `name = NULL` is more flexible but more to explain; overkill here.

My pick: `dupe_id`, with `dupe_group` as a fine second. Low stakes. Offer both on the issue and let sfirke choose.

### Could the default later flip from off to on, lifecycle-style?

Yes. Standard tidyverse pattern for changing a default (verified with lifecycle 1.0.5):

```r
get_dupes <- function(dat, ..., dupe_id = NULL) {
  if (is.null(dupe_id)) {
    lifecycle::deprecate_soft(  # later releases: deprecate_warn()
      when = "3.0.0",
      what = I("Calling `get_dupes()` without `dupe_id`"),
      details = c(
        i = "The default will change from `FALSE` to `TRUE` in janitor 3.1.0.",
        i = "Set `dupe_id = FALSE` to keep the current output, or `TRUE` to opt in now."
      )
    )
    dupe_id <- FALSE
  }
  ...
}
```

Prints: *"Calling `get_dupes()` without `dupe_id` was deprecated in janitor 3.0.0. ℹ The default will change…"*

Timeline:

1. Release N: add arg, default `NULL` → `FALSE`, `deprecate_soft()`. Only warns direct users (global env, the package's own tests), not other packages calling it.
2. Release N+1: `deprecate_warn()`. Warns everyone, once per 8 h.
3. Release N+2: default `TRUE`, drop the warning.

**But I wouldn't flip it for `dupe_id`.**

- Every `get_dupes()` call without the arg warns for 1–2 releases. That's the most common call. Remember the `summarise()` "`.groups`" message: people found it noisy for years.
- Flipping changes the output shape: `select(-dupe_count)`, `identical()`, snapshot tests, column positions all break.
- The gain is a column most calls don't need (jzadra's point).
- Better: opt-in forever. A global option like `options(janitor.dupe_id = TRUE)` would let you personally default it on, but the tidyverse design guide warns against options that change results (code behaves differently per machine). I'd skip that too.

## Bonus: get_dupes() is slow on ID-like keys

Now has its own draft issue + verified patch: [`draft-issue-get-dupes-speed.md`](draft-issue-get-dupes-speed.md), [`get-dupes-speed.patch`](get-dupes-speed.patch). Summary below is from the first pass.

Found while benchmarking. 2M rows, key `(a, b)` with ~1.9M distinct combos, i.e. the classic "is `person_id` unique?" check:

| Version | Time |
|---|---|
| `janitor::get_dupes(big, a, b)` | 12.5 s |
| `mutate(n(), .by)` instead of `add_count()` | 10.2 s |
| `vctrs::vec_group_id()` + `tabulate()` | **0.3 s** (whole function) |

- Why: `add_count()` evaluates `n()` once per group, i.e. ~1.9M R-level evaluations. Fine for `cyl`/`gear`, painful for IDs. At large-survey scale (20M-row files, ID checks) that's minutes.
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
