# v1.20 报告解读数据层: 目录定位、digest 读取、降级链、快照与上下文预算
# 夹具 (agent_test_make_report / agent_test_enrich_tab) 见 helper-agent.R

test_that("agent_report_resolve: 报告目录 / 根目录取最新 / 错误码", {
  td <- tempfile(); dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  rep1 <- agent_test_make_report(td, stamp = "20261205_101010")
  rep2 <- agent_test_make_report(td, stamp = "20261206_111111")
  Sys.setFileTime(rep1, Sys.time() - 3600)
  Sys.setFileTime(rep2, Sys.time())

  r1 <- diann.gui:::agent_report_resolve(rep1)
  expect_true(r1$ok)
  expect_identical(r1$dir, rep1)
  expect_true(r1$latest)

  rr <- diann.gui:::agent_report_resolve(td)
  expect_true(rr$ok)
  expect_identical(rr$dir, rep2)
  expect_length(rr$candidates, 2L)
  expect_identical(rr$candidates[[1]]$dir, rep2)

  miss <- diann.gui:::agent_report_resolve(file.path(td, "nope"))
  expect_false(miss$ok)
  expect_identical(miss$error, "report_dir_missing")

  empty <- file.path(td, "empty"); dir.create(empty)
  expect_identical(diann.gui:::agent_report_resolve(empty)$error, "report_dir_empty")

  junk <- file.path(td, "junk"); dir.create(junk)
  writeLines("x", file.path(junk, "a.txt"))
  expect_identical(diann.gui:::agent_report_resolve(junk)$error, "report_dir_empty")
})

test_that("agent_report_read: 无 digest 时 CSV 降级 / 多对比去重 / 脱敏", {
  td <- tempfile(); dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  sig1 <- data.frame(Protein.Group = c("P1", "P2", "P3"), Genes = c("G1", "G2", "G3"),
                     logFC = c(2, -1, 1.5), P.Value = c(.01, .02, .03),
                     adj.P.Val = c(.02, .04, .05), Significant = TRUE)
  sig2 <- data.frame(Protein.Group = c("P2", "P4"), Genes = c("G2", "G4"),
                     logFC = c(-1.5, 2.2), P.Value = c(.01, .005),
                     adj.P.Val = c(.03, .01), Significant = TRUE)
  params <- list(input_rows = 5000, proteins_final = 3200, n_samples = 12,
                 groups = c("KO", "Ctrl", "CT"), species = "Homo sapiens",
                 modules = c("qc", "de", "enrich"), mode = "multi",
                 generated_at = "2026-12-05T02:10:10Z", impute_method = "mnar",
                 min_detect_frac = 0.5, de_logFC_cutoff = 1, de_pval_cutoff = 0.05)
  rep <- agent_test_make_report(td, params = params, de_files = list(
    "05_de_significant_proteins_KO_vs_Ctrl.csv" = sig1,
    "05_de_significant_proteins_CT_vs_Ctrl.csv" = sig2), enrich = agent_test_enrich_tab())
  rd <- diann.gui:::agent_report_read(rep)
  expect_true(rd$ok)
  dg <- rd$digest
  expect_identical(dg$de$mode, "multi")
  expect_identical(dg$de$n_pairs, 2L)
  expect_identical(dg$de$union_sig, 4L)          # P1/P2/P3/P4, P2 去重
  expect_identical(dg$enrich$n_terms, 2L)
  expect_false(grepl("Output directory", dg$summary_md, fixed = TRUE))
  expect_false(grepl("/share/home", dg$summary_md, fixed = TRUE))
  expect_identical(as.integer(dg$prep$group_n$KO), 4L)
  expect_true("digest_missing" %in% dg$unavailable)
  txt <- diann.gui:::agent_report_digest_text(dg)
  expect_false(grepl("/share/home", txt, fixed = TRUE))
  expect_match(txt, "KO", fixed = TRUE)
})

test_that("agent_report_read: 优先读取 analysis_digest.json", {
  td <- tempfile(); dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  rep <- agent_test_make_report(td)
  params <- list(input_rows = 9000, proteins_final = 2500, n_samples = 8,
                 groups = c("KO", "Ctrl"), species = "Homo sapiens",
                 modules = c("qc", "de", "enrich"), mode = "single",
                 generated_at = "2026-12-05T03:00:00Z", impute_method = "mnar")
  dg <- diann.gui:::report_digest_build(
    prep = list(n_before = 9000, n_contam = 10, n_low = 100, n_final = 2500,
                snames = paste0("S", 1:8), groups = rep(c("KO", "Ctrl"), each = 4),
                group_levels = c("KO", "Ctrl"), n_groups = 2, miss_pct = 18.5,
                imp_pct = 18.5, n_missing = 100, n_imp = 100, impute_method = "mnar",
                min_detect_frac = 0.5, min_group_detect = 0, species = "Homo sapiens",
                n_batches = 2, combat_note = "ComBat applied", warnings = character(0)),
    qc = list(stats = list(pca_var = c(20, 10), cv_median = c(KO = .1, Ctrl = .12),
                           det_sample = c(KO = 2400, Ctrl = 2450),
                           cor_range = c(.9, .98)), warnings = character(0)),
    de = list(mode = "single", pairs = list(list(
               tag = "", contrast = "KO vs Ctrl",
               sig = data.frame(Protein.Group = "P1", Genes = "G1", logFC = 2,
                                P.Value = .01, adj.P.Val = .02, Significant = TRUE),
               sig_up = 1, sig_down = 0)),
             pair_stat = data.frame(Contrast = "KO vs Ctrl", FileTag = "",
                                    n_significant = 1, n_up = 1, n_down = 0),
             anova = NULL,
             sig = data.frame(Protein.Group = "P1", Genes = "G1", logFC = 2,
                              P.Value = .01, adj.P.Val = .02, Significant = TRUE),
             sig_up = 1, sig_down = 0, logFC_cutoff = 1, pval_cutoff = .05,
             p_adjust_method = "BH", warnings = character(0)),
    enrich = list(skipped = FALSE, sources = c("GO_BP"), n_sig = 1, n_sig_mapped = 1,
                  n_bg = 100, tables = list(all = data.frame(
                    Source = "GO_BP", ID = "GO:1", Description = "x",
                    GeneRatio = "2/10", BgRatio = "10/100", pvalue = .01,
                    p.adjust = .02, qvalue = .02, Count = 2)),
                  warnings = character(0)),
    params = params, modules = c("qc", "de", "enrich"), summary_md = "## md")
  writeLines(jsonlite::toJSON(dg, auto_unbox = TRUE, null = "null", digits = NA,
                              pretty = TRUE),
             file.path(rep, "analysis_digest.json"))
  rd <- diann.gui:::agent_report_read(rep)
  expect_true(rd$ok)
  expect_identical(as.integer(rd$digest$prep$n_final), 2500L)
  expect_identical(as.integer(rd$digest$prep$group_n$KO), 4L)
  expect_identical(as.integer(rd$digest$de$union_sig), 1L)
  expect_false("digest_missing" %in% rd$digest$unavailable)
  expect_identical(rd$digest$dir_name, basename(rep))
  expect_identical(jsonlite::fromJSON(file.path(rep, "analysis_params.json"))$mode, "single")
})

test_that("agent_report_read: 缺产物时降级并记录 unavailable", {
  td <- tempfile(); dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  rep <- file.path(td, "analysis_report_20261205_120000")
  dir.create(rep, recursive = TRUE)
  writeLines("x", file.path(rep, "report.html"))
  rd <- diann.gui:::agent_report_read(rep)
  expect_true(rd$ok)
  expect_true(all(c("params_missing", "summary_md_missing") %in% rd$digest$unavailable))
  expect_null(rd$digest$de)
  expect_true("no_results_dir" %in% rd$digest$unavailable)
  expect_identical(diann.gui:::agent_report_read(td)$error, "report_dir_invalid")
})

test_that("agent_report_params_echo: 白名单过滤敏感字段", {
  pub <- diann.gui:::agent_report_params_echo(list(
    input_rows = 1, mode = "single", notify_email = "a@b", project_desc = "x",
    job_name = "t", de_logFC_cutoff = 1))
  expect_true(all(c("input_rows", "mode", "de_logFC_cutoff") %in% names(pub)))
  expect_false(any(c("notify_email", "project_desc", "job_name") %in% names(pub)))
})

test_that("agent_snapshot_report / digest_text: 形状、预算与截断", {
  td <- tempfile(); dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  rep <- agent_test_make_report(td, enrich = agent_test_enrich_tab())
  rd <- diann.gui:::agent_report_read(rep)
  snap <- diann.gui:::agent_snapshot_report(rd$digest)
  expect_identical(snap$schema, "diann.gui/snapshot/1")
  expect_identical(snap$kind, "report")
  js <- as.character(jsonlite::toJSON(snap, auto_unbox = TRUE, null = "null", na = "null"))
  expect_lt(nchar(js), 5000L)
  short <- diann.gui:::agent_report_digest_text(rd$digest, max_chars = 300L)
  expect_lte(nchar(short), 320L)
})

test_that("agent_context_budget / messages: 分场景预算与报告快照标签", {
  b1 <- diann.gui:::agent_context_budget("param_review")
  expect_identical(b1$system, 18000L)
  expect_identical(b1$snapshot, 4000L)
  expect_identical(b1$user, 16000L)
  expect_identical(b1$extra, 0L)

  b2 <- diann.gui:::agent_context_budget("interpret")
  expect_identical(b2$extra, 16000L)
  expect_identical(b2$user, 27000L)

  snap <- list(kind = "report", report = list(dir_name = "r"), schema = "diann.gui/snapshot/1")
  m <- diann.gui:::agent_context_messages("interpret", snap, NULL, question = "解读",
                                          lang = "zh", extra = "EXTRA-TEXT")
  expect_length(m, 2L)
  expect_match(m[[2]]$content, "【报告快照】", fixed = TRUE)
  expect_match(m[[2]]$content, "【分析结果详解】", fixed = TRUE)
  expect_match(m[[2]]$content, "EXTRA-TEXT", fixed = TRUE)

  m2 <- diann.gui:::agent_context_messages("param_review", snap)
  expect_match(m2[[2]]$content, "【参数/作业快照】", fixed = TRUE)

  big <- diann.gui:::agent_context_messages("interpret", snap, NULL,
                                            extra = strrep("x", 30000L))
  expect_lte(nchar(big[[2]]$content), 27000L)
})
