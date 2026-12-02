# Draft issue: `get_dupes()` speed

Two uses:

1. **Upstream issue** for sfirke/janitor: copy everything between the `BEGIN`/`END` markers.
2. **Spec for an MR in this fork**: see "Fork MR plan" at the bottom.

Patch: [`get-dupes-speed.patch`](get-dupes-speed.patch) (applies cleanly to `main` @ c7c4489, `git apply 0-claude/get-dupes-speed.patch`).
Benchmarks + checks: [`issue-371-prototype.R`](issue-371-prototype.R).

<!-- ===================== BEGIN UPSTREAM ISSUE ===================== -->

**Title:** `get_dupes()` is slow when keys are near-unique (e.g. ID columns): counting via vctrs is ~140x faster

### What happens

`get_dupes()` gets slow when the key has many distinct values, which is the usual "is this ID unique?" check. 1M rows with a near-unique ID takes ~7 s. Almost all of that is `add_count()`.

```r
library(janitor)
set.seed(1)
df <- data.frame(id = sample(1e7, 1e6, replace = TRUE), x = runif(1e6))

system.time(res <- get_dupes(df, id))
#>    user  system elapsed
#>   7.501   0.192   7.777

# Same count with vctrs:
gid <- vctrs::vec_group_id(df["id"])
system.time(cnt <- tabulate(gid, attr(gid, "n"))[gid])
#>    user  system elapsed
#>   0.006   0.000   0.006
sum(cnt > 1) == nrow(res)
#> [1] TRUE
```

### Why

`add_count()` evaluates `n()` once per group in R. With ~1M groups, that's ~1M evaluations. `mutate(n(), .by = ...)` has the same cost (10 s vs 12.5 s on 2M rows). `vctrs::vec_group_id()` + `tabulate()` does the whole count in C.

### Benchmarks

Full `get_dupes()` with the change below vs current. 1M rows, `bench::mark()`, 3 iterations, `check = TRUE` (identical output).

| Key | Groups | Current | With vctrs | Speedup |
|---|---|---|---|---|
| 1 int col | 10 | 157 ms | 85 ms | 1.8x |
| 1 int col | ~10k | 181 ms | 98 ms | 1.9x |
| 1 int col (ID-like) | ~950k | 6.89 s | 50 ms | ~140x |
| int + chr cols | ~520k | 4.27 s | 249 ms | ~17x |

Never slower. Memory is equal or lower (115 MB → 47 MB in the ID case).

### Proposed change

```diff
-#' @importFrom rlang expr dots_n syms %||%
+#' @importFrom rlang expr dots_n syms %||% .env
 ...
   dupe_count <- NULL # to appease NOTE for CRAN; does nothing.

+  # Count rows per key combination in C via vctrs. add_count() evaluates n()
+  # once per group, which is slow when keys are near-unique (e.g. ID columns).
+  rownames(dat) <- NULL # add_count() dropped row names; keep output identical
+  gid <- vctrs::vec_group_id(vctrs::new_data_frame(unclass(dat)[var_names]))
+  cnt <- tabulate(gid, attr(gid, "n"))[gid]

   dupes <- dat %>%
-    dplyr::add_count(!!!nms, name = "dupe_count") %>%
+    dplyr::mutate(dupe_count = .env$cnt) %>%
     dplyr::filter(dupe_count > 1) %>%
```

Plus `vctrs` in `Imports`.

### Compatibility

- Existing `get_dupes` tests pass unchanged (26 expectations).
- Output is `identical()` to the current version on: data.frame, tibble, grouped tibble, data.table, tidyselect specs, all-columns call, `NA`/`NaN` keys, factor/Date/character keys, no dupes, columns named `n` or with spaces.
- `vctrs` is already a hard dependency of dplyr, so no new install for users.
- Details:
  - `unclass(dat)[var_names]` instead of `dat[var_names]`: avoids data.table's `dt["x"]` join semantics and "sticky" columns like sf geometry.
  - `rownames(dat) <- NULL`: `add_count()` drops data.frame row names, `mutate()` keeps them. This keeps output identical. (Keeping row names, e.g. mtcars car names, might be nicer, but that's a behaviour change for a separate discussion.)
  - `.env$cnt`: so a data column named `cnt` can't shadow the local vector.

Happy to open a PR if this sounds good. Related: #371 (the opt-in dupe group id would sit on the same code).

<details><summary>Session info</summary>

R 4.6.2 (2026-10-29), janitor 2.2.1, dplyr 1.2.1, vctrs 0.7.3, Linux.

</details>

<!-- ====================== END UPSTREAM ISSUE ====================== -->

## Fork MR plan

Branch off `main` (not this notes branch), e.g. `get-dupes-speed`.

1. `git apply 0-claude/get-dupes-speed.patch` (patch lives on the notes branch; `git show <notes-branch>:0-claude/get-dupes-speed.patch | git apply`).
2. `devtools::document()`. Check NAMESPACE gets `importFrom(rlang,.env)`. Don't commit an unrelated `RoxygenNote` bump if your roxygen2 is newer.
3. Tests to add in `tests/testthat/test-get-dupes.R`:
   - high-cardinality key: result equals a `dplyr::add_count()` reference on ~1e4 rows;
   - data.table input returns same rows as data.frame input;
   - columns named `gid` / `cnt` don't break the count;
   - data.frame row names: dropped, as before.
4. `NEWS.md`: "`get_dupes()` is much faster when the key has many distinct values, e.g. ID columns (#xxx)."
5. `devtools::check()`.
6. File the upstream issue (text above), wait for sfirke's OK, then PR upstream.

Open questions:

- Bundle with #371 `dupe_id`, or keep separate? I'd keep separate: perf change is invisible to users, `dupe_id` adds API and needs a naming decision.
- Keep row names instead of dropping them? Separate issue if at all.
