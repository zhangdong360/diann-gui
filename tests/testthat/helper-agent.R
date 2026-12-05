# v1.20 报告解读测试夹具: 造最小报告目录 (params/md/_results)

agent_test_make_report <- function(root, stamp = "20261205_101010", params = NULL, md = NULL,
                                   de_files = NULL, enrich = NULL, report_html = TRUE) {
  dir.create(root, showWarnings = FALSE, recursive = TRUE)
  rep <- file.path(root, paste0("analysis_report_", stamp))
  dir.create(rep, recursive = TRUE, showWarnings = FALSE)
  dir.create(file.path(rep, "data"), showWarnings = FALSE)
  dir.create(file.path(rep, "_results"), showWarnings = FALSE)
  if (isTRUE(report_html)) writeLines("<!doctype html><title>report</title>",
                                      file.path(rep, "report.html"))
  if (is.null(params)) {
    params <- list(input_rows = 5000, proteins_final = 3200, n_samples = 12,
                   groups = c("KO", "Ctrl"), species = "Homo sapiens",
                   modules = c("qc", "de", "enrich"), mode = "single",
                   generated_at = "2026-12-05T02:10:10Z", control_grp = "Ctrl",
                   impute_method = "mnar", min_detect_frac = 0.5,
                   de_logFC_cutoff = 1, de_pval_cutoff = 0.05,
                   enrich_pval_cutoff = 0.05, enrich_qval_cutoff = 0.2,
                   enrich_use_kegg = TRUE, enrich_ont = c("BP", "MF", "CC"),
                   cor_min = 0.8, cv_bins = 40)
  }
  writeLines(jsonlite::toJSON(params, auto_unbox = TRUE, null = "null", digits = NA,
                              pretty = TRUE),
             file.path(rep, "analysis_params.json"))
  if (is.null(md)) {
    md <- c("# Proteomics Analysis Summary Report", "",
            "- Output directory: /share/home/zhangd/secret/report", "",
            "## 1. Input", "- Raw protein entries: 5000", "- Samples: 12 (A1, A2)",
            "- Groups: KO (n=4)、Ctrl (n=8)", "- Species detected: Homo sapiens", "",
            "## 3. Missing values", "- Missing rate per sample: A1=12.0%, A2=8.5%",
            "- Imputation method: mnar")
  }
  writeLines(md, file.path(rep, "08_summary_report.md"))
  if (!is.null(de_files)) {
    for (nm in names(de_files)) {
      utils::write.csv(de_files[[nm]], file.path(rep, "_results", nm), row.names = FALSE)
    }
  }
  if (!is.null(enrich)) {
    utils::write.csv(enrich, file.path(rep, "_results", "06_enrichment_go_kegg.csv"),
                     row.names = FALSE)
  }
  rep
}

agent_test_enrich_tab <- function() {
  data.frame(Source = c("GO_BP", "KEGG"), ID = c("GO:1", "ko00010"),
             Description = c("x", "y"), GeneRatio = c("2/10", "3/10"),
             BgRatio = c("10/100", "10/100"), pvalue = c(0.01, 0.02),
             p.adjust = c(0.04, 0.05), qvalue = c(0.04, 0.05), Count = c(2, 3))
}
