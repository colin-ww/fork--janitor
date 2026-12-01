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
  gid <- vctrs::vec_group_id(dat[var_names])
  dupes <- dat |>
    dplyr::mutate(dupe_count = tabulate(gid, attr(gid, "n"))[gid]) |>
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
  col_named_n  = \(f) f(tibble(n = c(1, 1, 2), `a b` = c(1, 1, 1)), n, `a b`)
)
ref <- purrr::map(cases, \(cs) suppressMessages(cs(get_dupes)))
purrr::imap_lgl(cases, \(cs, nm) identical(cs(get_dupes_id), ref[[nm]])) |> print()
purrr::imap_lgl(cases, \(cs, nm) identical(cs(get_dupes_fast), ref[[nm]])) |> print()

# --- Demo ---------------------------------------------------------------------
mtcars |> get_dupes_id(cyl, gear, dupe_id = TRUE) |> distinct(cyl, gear, dupe_count, dupe_id) |> print()
# grouped input: ids span groups (detection ignores groups, as get_dupes does)
mtcars |> group_by(am) |> get_dupes_id(cyl, gear, dupe_id = TRUE) |>
  distinct(am, cyl, gear, dupe_id) |> arrange(dupe_id) |> print()

# --- Timing: 2M rows, high-cardinality key (typical "is this ID unique?") ------
set.seed(1)
big <- tibble(a = sample(1e5, 2e6, TRUE), b = sample(letters, 2e6, TRUE), v = runif(2e6))
bench <- \(lab, e) cat(sprintf("%-32s %6.2fs\n", lab, system.time(e)[["elapsed"]]))
bench("janitor::get_dupes",           r1 <- get_dupes(big, a, b))
bench("get_dupes_id(dupe_id = TRUE)", r2 <- get_dupes_id(big, a, b, dupe_id = TRUE))
bench("get_dupes_fast(dupe_id = TRUE)", r3 <- get_dupes_fast(big, a, b, dupe_id = TRUE))
cat("fast == patched:", identical(r2, r3), "\n")
