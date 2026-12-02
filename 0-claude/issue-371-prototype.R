# Prototype for sfirke/janitor#371: get_dupes() + dupe group id column
# Notes: 0-claude/issue-371-get-dupes-dupe-id.md
# Run: Rscript 0-claude/issue-371-prototype.R   (uses installed janitor as reference)

suppressPackageStartupMessages({
  library(dplyr)
  library(janitor)
})

# --- Option A: minimal patch to current get_dupes() ---------------------------
# Same body as janitor 2.2.1 (messages trimmed), plus `dupe_id` arg + 1 mutate.
# Id added BEFORE regrouping, otherwise ids would restart within each group.
get_dupes_id <- function(dat, ..., dupe_id = FALSE) {
  pos <- tidyselect::eval_select(rlang::expr(c(...)), data = dat)
  is_grouped <- dplyr::is_grouped_df(dat)
  if (is_grouped) {
    dat_groups <- dplyr::group_vars(dat)
    dat <- dplyr::ungroup(dat)
  }
  var_names <- if (rlang::dots_n(...) == 0) names(dat) else names(pos)
  nms <- rlang::syms(var_names)

  dupes <- dat |>
    dplyr::add_count(!!!nms, name = "dupe_count") |>
    dplyr::filter(dupe_count > 1) |>
    dplyr::select(!!!nms, dupe_count, dplyr::everything()) |>
    dplyr::arrange(dplyr::desc(dupe_count), !!!nms)

  # NEW: rows are sorted by the key vars, so each combo is one contiguous run
  if (dupe_id) {
    dupes <- dupes |>
      dplyr::mutate(dupe_id = dplyr::consecutive_id(!!!nms), .after = dupe_count)
  }

  if (is_grouped) dupes <- dplyr::group_by(dupes, !!!rlang::syms(dat_groups))
  dupes
}

# --- Option B: same + vctrs counting (perf, separate PR idea) ------------------
# add_count() evaluates n() once per group: slow with many groups (ID columns).
# vctrs::vec_group_id() + tabulate() does the count in C. vctrs is already a
# hard dependency of dplyr, so adding it to janitor Imports costs nothing.
get_dupes_fast <- function(dat, ..., dupe_id = FALSE) {
  pos <- tidyselect::eval_select(rlang::expr(c(...)), data = dat)
  is_grouped <- dplyr::is_grouped_df(dat)
  if (is_grouped) {
    dat_groups <- dplyr::group_vars(dat)
    dat <- dplyr::ungroup(dat)
  }
  var_names <- if (rlang::dots_n(...) == 0) names(dat) else names(pos)
  nms <- rlang::syms(var_names)

  rownames(dat) <- NULL # add_count() drops row names; match that exactly
  # unclass(): plain list of key cols. Avoids data.table's dt["x"] join
  # semantics and sticky cols (e.g. sf geometry) that dat[var_names] would keep.
  gid <- vctrs::vec_group_id(vctrs::new_data_frame(unclass(dat)[var_names]))
  cnt <- tabulate(gid, attr(gid, "n"))[gid]
  dupes <- dat |>
    # .env: a data column named `cnt` must not shadow the local vector
    dplyr::mutate(dupe_count = .env$cnt) |>
    dplyr::filter(dupe_count > 1) |>
    dplyr::select(!!!nms, dupe_count, dplyr::everything()) |>
    dplyr::arrange(dplyr::desc(dupe_count), !!!nms)

  if (dupe_id) {
    dupes <- dupes |>
      dplyr::mutate(dupe_id = dplyr::consecutive_id(!!!nms), .after = dupe_count)
  }

  if (is_grouped) dupes <- dplyr::group_by(dupes, !!!rlang::syms(dat_groups))
  dupes
}

# --- Check: same output as janitor::get_dupes() when dupe_id = FALSE ----------
cases <- list(
  df_2vars     = \(f) f(mtcars, cyl, gear),
  tibble       = \(f) f(as_tibble(mtcars), cyl, gear),
  tidyselect   = \(f) f(mtcars, -c(wt, qsec)),
  all_cols     = \(f) suppressMessages(f(mtcars)),
  na_keys      = \(f) f(tibble(k = c(NA, NA, 1, 1, 2, NaN, NaN), v = 1:7), k),
  grouped      = \(f) f(group_by(mtcars, am), cyl, gear),
  no_dupes     = \(f) suppressMessages(f(mtcars, mpg, wt, qsec)),
  col_named_n  = \(f) f(tibble(n = c(1, 1, 2), `a b` = c(1, 1, 1)), n, `a b`),
  types        = \(f) f(tibble(fct = factor(c("a", "a", "b"), levels = c("a", "b", "z")),
                               dt = as.Date("2020-01-01") + c(0, 0, 1),
                               chr = c("x", "x", "y")), fct, dt, chr),
  data_table   = \(f) f(data.table::as.data.table(mtcars), cyl, gear),
  shadow_names = \(f) f(tibble(gid = c(1, 1, 2), cnt = c(5, 5, 5)), gid)
)
ref <- purrr::map(cases, \(cs) suppressMessages(cs(get_dupes)))
purrr::imap_lgl(cases, \(cs, nm) identical(cs(get_dupes_id), ref[[nm]])) |> print()
purrr::imap_lgl(cases, \(cs, nm) identical(cs(get_dupes_fast), ref[[nm]])) |> print()

# --- Demo ---------------------------------------------------------------------
mtcars |> get_dupes_id(cyl, gear, dupe_id = TRUE) |> distinct(cyl, gear, dupe_count, dupe_id) |> print()

# Grouped input: why post-hoc consecutive_id() goes wrong.
# get_dupes() ungroups -> finds dupes over ALL rows -> regroups the output.
# A mutate() afterwards then runs once PER GROUP, so ids restart in each group.
resp <- tibble(
  prov    = c("AB", "AB", "AB", "BC", "BC", "BC"),
  resp_id = c(101, 101, 102, 102, 201, 201)
) |> group_by(prov)
resp |> get_dupes(resp_id) |> mutate(dupe_id = consecutive_id(resp_id)) |> print()  # wrong
resp |> get_dupes_id(resp_id, dupe_id = TRUE) |> print()                             # right

# --- Timing: 1M rows, low -> high key cardinality ----------------------------
# High cardinality = the classic "is this ID unique?" check.
set.seed(1)
n <- 1e6
big <- tibble(
  g10   = sample(10, n, TRUE),                   # 10 groups
  g10k  = sample(1e4, n, TRUE),                  # ~10k groups
  id    = sample(1e7, n, TRUE),                  # ~950k groups, few dupes
  chr   = sample(c(letters, LETTERS), n, TRUE),
  v     = runif(n)
)
specs <- list(
  "10 groups"      = rlang::exprs(g10),
  "10k groups"     = rlang::exprs(g10k),
  "~1M groups"     = rlang::exprs(id),
  "~520k groups, 2 keys (int + chr)" = rlang::exprs(g10k, chr)
)
timings <- purrr::imap(specs, \(vars, lab) {
  bench::mark(
    current = get_dupes(big, !!!vars),
    vctrs   = get_dupes_fast(big, !!!vars),
    iterations = 3, check = TRUE, filter_gc = FALSE
  ) |>
    transmute(keys = lab, version = as.character(expression), median, mem_alloc)
}) |> bind_rows()
print(timings, n = Inf)
