# v1.20 报告 digest: report_build 落盘 analysis_digest.json + zip 携带

test_that("report_build: 生成 analysis_digest.json 且关键字段完整", {
  skip_analysis_report()
  p <- prep_run(make_fixture_pg_matrix(seed = 42), params = list())
  qc <- qc_compute(p)
  de <- de_compute(p)
  out_root <- file.path(tempdir(), sprintf("andg_%d", as.integer(Sys.time())))
  on.exit(unlink(out_root, recursive = TRUE), add = TRUE)
  params <- list(source = "diann", de_logFC_cutoff = 1, de_pval_cutoff = 0.05,
                 de_p_adjust_method = "BH", min_detect_frac = 0.5,
                 impute_method = "mnar")
  res <- report_build(out_root, p, qc, de, NULL, params, modules = c("qc", "de"))
  f <- file.path(res$dir, "analysis_digest.json")
  expect_true(file.exists(f))
  dg <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  expect_identical(dg$schema, "diann.gui/analysis_digest/1")
  expect_identical(as.integer(dg$prep$n_final), as.integer(p$n_final))
  expect_identical(as.integer(dg$prep$n_samples), length(p$snames))
  expect_identical(as.integer(dg$prep$group_n$A), 3L)
  expect_true(is.finite(as.numeric(dg$prep$miss_pct)))
  expect_identical(dg$de$mode, "single")
  expect_gt(as.numeric(dg$de$pairs[[1]]$n_sig), 0L)
  expect_null(dg$enrich)
  expect_true("enrich_missing" %in% as.character(unlist(dg$unavailable)))
})

test_that("报告 zip 含 digest 且排除 _results/", {
  skip_analysis_report(); skip_if_not_installed("zip")
  p <- prep_run(make_fixture_pg_matrix(seed = 43), params = list())
  qc <- qc_compute(p)
  de <- de_compute(p)
  out_root <- file.path(tempdir(), sprintf("andgz_%d", as.integer(Sys.time())))
  on.exit(unlink(out_root, recursive = TRUE), add = TRUE)
  res <- report_build(out_root, p, qc, de, NULL, list(), modules = c("qc", "de"))
  zf <- file.path(out_root, "report.zip")
  err <- diann.gui:::an_report_make_zip(res$dir, zf)
  expect_null(err)
  expect_true(file.exists(zf))
  files <- utils::unzip(zf, list = TRUE)$Name
  expect_true("analysis_digest.json" %in% files)
  expect_false(any(grepl("^_results(/|$)", files)))
})

test_that("report_digest_build: 上限、group_n 与 unavailable", {
  sig <- data.frame(Protein.Group = sprintf("P%02d", 1:30),
                    Genes = sprintf("G%02d", 1:30),
                    logFC = rep(c(1, -1), 15),
                    P.Value = seq(0.001, 0.03, length.out = 30),
                    adj.P.Val = seq(0.01, 0.2, length.out = 30),
                    Significant = TRUE)
  en <- data.frame(Source = "GO_BP", ID = sprintf("GO:%d", 1:30),
                   Description = sprintf("term %d", 1:30), GeneRatio = "2/10",
                   BgRatio = "10/100", pvalue = 0.01,
                   p.adjust = seq(0.01, 0.3, length.out = 30),
                   qvalue = 0.01, Count = 2)
  dg <- diann.gui:::report_digest_build(
    prep = list(n_before = 100, n_contam = 0, n_low = 0, n_final = 50,
                snames = paste0("S", 1:4), groups = c("A", "A", "B", "B"),
                group_levels = c("A", "B"), n_groups = 2, miss_pct = NA_real_,
                imp_pct = NA_real_, n_missing = 0, n_imp = 0, impute_method = "none",
                min_detect_frac = 0.5, min_group_detect = 0, species = "Homo sapiens",
                n_batches = 0, warnings = character(0)),
    de = list(mode = "single", pairs = list(list(tag = "", contrast = "B vs A",
              sig = sig, sig_up = 15, sig_down = 15)), pair_stat = NULL, anova = NULL,
              sig = sig, sig_up = 15, sig_down = 15, logFC_cutoff = 1,
              pval_cutoff = 0.05, p_adjust_method = "BH", warnings = character(0)),
    enrich = list(skipped = FALSE, sources = "GO_BP", n_sig = 30, n_sig_mapped = 30,
                  n_bg = 50, tables = list(all = en), warnings = character(0)),
    params = list(mode = "single", de_logFC_cutoff = 1), modules = c("de", "enrich"),
    summary_md = strrep("s", 7000L))
  expect_identical(as.integer(dg$prep$group_n$A), 2L)
  expect_identical(as.integer(dg$prep$group_n$B), 2L)
  expect_true("miss_pct_unavailable" %in% dg$unavailable)
  expect_equal(length(dg$enrich$top), 20L)
  expect_equal(nchar(dg$summary_md), 6000L)
  expect_equal(length(dg$de$pairs[[1]]$top), 20L)
})

test_that("agent_report_read 忽略 schema 不符的 digest 并降级", {
  td <- tempfile(); dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  sig <- data.frame(Protein.Group = "P1", Genes = "G1", logFC = 2,
                    P.Value = .01, adj.P.Val = .02, Significant = TRUE)
  rep <- agent_test_make_report(td, de_files = list(
    "05_de_significant_proteins.csv" = sig), enrich = agent_test_enrich_tab())
  writeLines('{"schema":"other/1","prep":{"n_final":1}}',
             file.path(rep, "analysis_digest.json"))
  rd <- diann.gui:::agent_report_read(rep)
  expect_true(rd$ok)
  expect_true("digest_missing" %in% rd$digest$unavailable)
  expect_identical(as.integer(rd$digest$de$n_pairs), 1L)
})
