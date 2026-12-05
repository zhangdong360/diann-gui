# ============================================================
# agent-report.R — 下游分析报告定位、产物摘要 (digest) 与快照
#
# 报告由 R/analysis-report.R 的 report_build() 生成:
#   <root>/analysis_report_<YYYYmmdd_HHMMSS>/
#     report.html / 08_summary_report.md / analysis_params.json
#     analysis_digest.json   (v1.20 起由 report_build 构建时落盘)
#     data/*.html|svg|png    (报告内嵌表与图)
#     _results/*.csv         (结构化结果; zip 打包时排除)
# 本文件只读报告目录内固定文件名, 不按用户输入拼接任意路径。
# ============================================================

AGENT_REPORT_DIGEST_SCHEMA <- "diann.gui/analysis_digest/1"
AGENT_REPORT_SNAPSHOT_KIND <- "report"
AGENT_REPORT_DIR_PATTERN <- "^analysis_report_[0-9]{8}_[0-9]{6}$"

# analysis_params.json 里允许外发的参数键 (白名单)
AGENT_REPORT_PARAM_FIELDS <- c(
  "input_rows", "proteins_final", "n_samples", "groups", "species", "modules",
  "mode", "generated_at", "control_grp", "source", "file_name",
  "min_detect_frac", "min_group_detect", "impute_method",
  "de_logFC_cutoff", "de_pval_cutoff", "de_p_adjust_method",
  "enrich_pval_cutoff", "enrich_qval_cutoff", "enrich_p_adjust_method",
  "enrich_use_kegg", "enrich_kegg_online", "enrich_ont", "cor_min", "cv_bins"
)

agent_report_default_caps <- function() {
  list(max_file_bytes = 2e6, max_table_rows = 20L, max_summary_chars = 6000L,
       max_digest_text_chars = 16000L, max_csv_rows = 5000L, max_terms = 20L)
}

# ---- 目录定位 ----

agent_report_is_report <- function(dir) {
  if (!agent_chr1(dir) || !dir.exists(dir)) return(FALSE)
  any(file.exists(file.path(dir, c("analysis_params.json", "report.html"))))
}

agent_report_dir_timestamp <- function(name) {
  m <- regmatches(name, regexec("analysis_report_([0-9]{8})_([0-9]{6})", name))[[1]]
  if (length(m) < 3L) return(NA_character_)
  paste0(substr(m[2], 1, 4), "-", substr(m[2], 5, 6), "-", substr(m[2], 7, 8),
         " ", substr(m[3], 1, 2), ":", substr(m[3], 3, 4), ":", substr(m[3], 5, 6))
}

# 用户输入 (报告根目录或报告目录) -> 唯一报告目录
# 返回 list(ok, dir, candidates, latest, error)
agent_report_resolve <- function(path) {
  p <- trimws(as.character(path %||% ""))
  if (!nzchar(p)) return(list(ok = FALSE, error = "report_dir_missing"))
  p <- path.expand(p)
  if (!dir.exists(p)) return(list(ok = FALSE, error = "report_dir_missing", dir = p))
  if (file.access(p, 4) != 0) return(list(ok = FALSE, error = "report_dir_unreadable", dir = p))
  if (agent_report_is_report(p)) {
    return(list(ok = TRUE, dir = p, candidates = list(), latest = TRUE,
                error = NULL))
  }
  subs <- list.dirs(p, full.names = TRUE, recursive = FALSE)
  subs <- subs[nzchar(subs) & basename(subs) != basename(p)]
  subs <- subs[grepl(AGENT_REPORT_DIR_PATTERN, basename(subs))]
  if (!length(subs)) return(list(ok = FALSE, error = "report_dir_empty", dir = p))
  subs <- subs[file.exists(file.path(subs, "analysis_params.json")) |
                 file.exists(file.path(subs, "report.html"))]
  if (!length(subs)) return(list(ok = FALSE, error = "report_dir_empty", dir = p))
  mt <- file.info(subs)$mtime
  ord <- order(mt, basename(subs), decreasing = TRUE)
  subs <- subs[ord]
  cands <- lapply(subs, function(d) list(
    dir = d, name = basename(d),
    generated_at = agent_report_dir_timestamp(basename(d))))
  list(ok = TRUE, dir = subs[1], candidates = cands, latest = FALSE, error = NULL)
}

# 目录产物清单 (只列名字与根文件大小, 不读内容)
agent_report_inventory <- function(dir) {
  root_files <- c("report.html", "08_summary_report.md", "analysis_params.json",
                  "analysis_digest.json")
  root <- lapply(root_files, function(f) {
    p <- file.path(dir, f)
    if (file.exists(p)) list(exists = TRUE, size = as.numeric(file.size(p))) else
      list(exists = FALSE, size = NA_real_)
  })
  names(root) <- root_files
  list(
    root = root,
    data = list.files(file.path(dir, "data"), pattern = "[.](html|svg|png)$",
                      full.names = FALSE),
    results = list.files(file.path(dir, "_results"), pattern = "[.]csv$",
                         full.names = FALSE)
  )
}

# ---- 参数白名单 ----

agent_report_params_echo <- function(params) {
  if (is.null(params) || !is.list(params)) return(NULL)
  keep <- intersect(names(params), AGENT_REPORT_PARAM_FIELDS)
  if (!length(keep)) return(NULL)
  out <- lapply(keep, function(k) {
    v <- params[[k]]
    if (is.null(v) || length(v) == 0L) return(NULL)
    if (is.list(v) || is.data.frame(v)) return(NULL)
    v <- v[!is.na(v)]
    if (!length(v)) return(NULL)
    v
  })
  names(out) <- keep
  out[!vapply(out, is.null, logical(1))]
}

# ---- digest 构造 (构建期与读取期共用) ----

# 差异结果摘要: 每对比显著数 + top 行 (按 adj.P.Val)
agent_report_de_digest <- function(de, top_n = 20L) {
  if (is.null(de)) return(NULL)
  pairs <- list()
  all_sig <- NULL
  if (is.list(de$pairs)) {
    for (pt in de$pairs) {
      sg <- pt$sig
      if (is.data.frame(sg) && nrow(sg)) {
        all_sig <- if (is.null(all_sig)) sg else rbind(all_sig, sg)
      }
      pairs[[length(pairs) + 1L]] <- list(
        tag = as.character(pt$tag %||% ""),
        contrast = as.character(pt$contrast %||% ""),
        n_sig = if (is.data.frame(sg)) nrow(sg) else 0L,
        n_up = as.integer(pt$sig_up %||% NA_integer_),
        n_down = as.integer(pt$sig_down %||% NA_integer_),
        top = agent_report_top_de_rows(sg, top_n)
      )
    }
  }
  pair_stat <- NULL
  if (is.data.frame(de$pair_stat) && nrow(de$pair_stat)) {
    ps <- utils::head(de$pair_stat, 10L)
    pair_stat <- lapply(seq_len(nrow(ps)), function(i) {
      row <- as.list(ps[i, , drop = FALSE])
      row
    })
  }
  list(
    mode = as.character(de$mode %||% "none"),
    n_pairs = length(pairs),
    pairs = pairs,
    union_sig = if (is.data.frame(de$sig)) nrow(de$sig) else 0L,
    anova_sig = if (!is.null(de$anova) && is.data.frame(de$anova$sig))
      nrow(de$anova$sig) else NA_integer_,
    anova_ref = if (!is.null(de$anova)) as.character(de$anova$ref %||% NA_character_) else NULL,
    pair_stat = pair_stat,
    sig_up = as.integer(de$sig_up %||% NA_integer_),
    sig_down = as.integer(de$sig_down %||% NA_integer_),
    logFC_cutoff = as.numeric(de$logFC_cutoff %||% NA_real_),
    pval_cutoff = as.numeric(de$pval_cutoff %||% NA_real_),
    p_adjust_method = as.character(de$p_adjust_method %||% NA_character_)
  )
}

agent_report_top_de_rows <- function(df, n = 20L) {
  if (!is.data.frame(df) || !nrow(df)) return(list())
  keep <- intersect(c("Protein.Group", "Genes", "logFC", "P.Value", "adj.P.Val",
                      "Significant"), colnames(df))
  if (!length(keep)) return(list())
  d <- df[, keep, drop = FALSE]
  if ("adj.P.Val" %in% keep) d <- d[order(d$adj.P.Val), , drop = FALSE]
  d <- utils::head(d, n)[, keep, drop = FALSE]
  lapply(seq_len(nrow(d)), function(i) {
    row <- lapply(keep, function(k) {
      v <- d[[k]][i]
      if (is.factor(v)) v <- as.character(v)
      v
    })
    names(row) <- keep
    row
  })
}

agent_report_enrich_digest <- function(enrich, cap_terms = 20L) {
  if (is.null(enrich)) return(NULL)
  skipped <- isTRUE(enrich$skipped)
  tb <- enrich$tables$all
  top <- list()
  n_terms <- 0L
  if (!skipped && is.data.frame(tb) && nrow(tb)) {
    n_terms <- nrow(tb)
    keep <- intersect(c("Source", "ID", "Description", "GeneRatio", "p.adjust", "Count"),
                      colnames(tb))
    if (length(keep) && "p.adjust" %in% keep) {
      d <- tb[order(tb$p.adjust), , drop = FALSE]
      d <- utils::head(d[, keep, drop = FALSE], cap_terms)
      top <- lapply(seq_len(nrow(d)), function(i) {
        row <- lapply(keep, function(k) {
          v <- d[[k]][i]
          if (is.factor(v)) v <- as.character(v)
          v
        })
        names(row) <- keep
        row
      })
    }
  }
  list(
    skipped = skipped,
    reason = if (skipped) as.character(enrich$reason %||% NA_character_) else NULL,
    sources = as.character(enrich$sources %||% character(0)),
    n_sig = as.integer(enrich$n_sig %||% NA_integer_),
    n_sig_mapped = as.integer(enrich$n_sig_mapped %||% NA_integer_),
    n_bg = as.integer(enrich$n_bg %||% NA_integer_),
    n_terms = as.integer(n_terms),
    top = top
  )
}

# 构建完整 digest (report_build 时调用; 也供测试用)
report_digest_build <- function(prep = NULL, qc = NULL, de = NULL, enrich = NULL,
                                params = list(), modules = character(),
                                summary_md = NULL) {
  d <- list(
    schema = AGENT_REPORT_DIGEST_SCHEMA,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    modules = as.character(modules %||% character(0)),
    prep = NULL, qc = NULL, de = NULL, enrich = NULL,
    params_echo = agent_report_params_echo(params),
    summary_md = if (agent_chr1(summary_md)) substr(as.character(summary_md), 1L, 6000L) else NULL,
    unavailable = character(0)
  )
  if (!is.null(prep)) {
    gl <- as.character(prep$group_levels %||% character(0))
    gvec <- tryCatch(as.character(prep$groups), error = function(e) character(0))
    group_n <- integer(0)
    if (length(gvec) && length(gl)) {
      group_n <- stats::setNames(as.integer(table(factor(gvec, levels = gl))), gl)
    }
    d$prep <- list(
      n_before = as.integer(prep$n_before %||% NA_integer_),
      n_contam = as.integer(prep$n_contam %||% NA_integer_),
      n_low = as.integer(prep$n_low %||% NA_integer_),
      n_final = as.integer(prep$n_final %||% NA_integer_),
      n_samples = length(prep$snames %||% character(0)),
      n_groups = as.integer(prep$n_groups %||% NA_integer_),
      group_levels = gl,
      group_n = as.list(group_n),
      snames = as.character(prep$snames %||% character(0)),
      miss_pct = round(as.numeric(prep$miss_pct %||% NA_real_), 2),
      imp_pct = round(as.numeric(prep$imp_pct %||% NA_real_), 2),
      n_missing = as.integer(prep$n_missing %||% NA_integer_),
      n_imp = as.integer(prep$n_imp %||% NA_integer_),
      impute_method = as.character(prep$impute_method %||% NA_character_),
      min_detect_frac = as.numeric(prep$min_detect_frac %||% NA_real_),
      min_group_detect = as.integer(prep$min_group_detect %||% NA_integer_),
      species = as.character(prep$species %||% NA_character_),
      n_batches = as.integer(prep$n_batches %||% 0L),
      batch_note = if (agent_chr1(prep$combat_note)) as.character(prep$combat_note) else NULL,
      warnings = as.character(prep$warnings %||% character(0))
    )
  }
  if (!is.null(qc) && !is.null(qc$stats)) {
    pv <- qc$stats$pca_var %||% c(NA_real_, NA_real_)
    cr <- qc$stats$cor_range %||% c(NA_real_, NA_real_)
    cv <- qc$stats$cv_median %||% numeric(0)
    det <- qc$stats$det_sample %||% integer(0)
    d$qc <- list(
      pca_var = as.numeric(utils::head(pv, 2)),
      cv_median = as.list(stats::setNames(round(as.numeric(cv), 4), names(cv) %||% NULL)),
      det_sample = as.list(stats::setNames(as.integer(det), names(det) %||% NULL)),
      cor_range = as.numeric(utils::head(cr, 2)),
      warnings = as.character(qc$warnings %||% character(0))
    )
  }
  if (!is.null(de)) d$de <- agent_report_de_digest(de)
  if (!is.null(enrich)) d$enrich <- agent_report_enrich_digest(enrich)
  unavail <- character(0)
  if (is.null(d$params_echo)) unavail <- c(unavail, "params_missing")
  if (is.null(d$summary_md)) unavail <- c(unavail, "summary_md_missing")
  if (is.null(d$de)) unavail <- c(unavail, "de_missing")
  if (is.null(d$enrich)) unavail <- c(unavail, "enrich_missing")
  if (!is.null(d$prep)) {
    if (!length(d$prep$group_n)) unavail <- c(unavail, "group_n_unavailable")
    if (!is.finite(d$prep$miss_pct)) unavail <- c(unavail, "miss_pct_unavailable")
  }
  d$unavailable <- unique(c(d$unavailable, unavail))
  d
}

# ---- 读取期: 解析报告目录 ----

agent_report_read_digest_json <- function(path) {
  j <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(j)) return(NULL)
  if (!identical(as.character(j$schema %||% ""), AGENT_REPORT_DIGEST_SCHEMA)) return(NULL)
  j
}

agent_report_read_csv <- function(path, max_rows = 5000L) {
  if (!file.exists(path) || file.size(path) == 0) return(NULL)
  tryCatch(utils::read.csv(path, nrows = as.integer(max_rows), check.names = FALSE,
                           stringsAsFactors = FALSE),
           error = function(e) NULL)
}

# 从 08_summary_report.md 尽力解析分组样本数与最大缺失率
agent_report_parse_summary <- function(txt) {
  out <- list(group_n = NULL, miss_pct = NA_real_)
  if (!agent_chr1(txt) || !nzchar(txt)) return(out)
  lines <- strsplit(txt, intToUtf8(10), fixed = TRUE)[[1]]
  gl <- lines[grepl("^- Groups:", lines)]
  if (length(gl)) {
    lhs <- sub("^- Groups:[[:space:]]*", "", gl[1])
    m <- regmatches(lhs, gregexpr("([^、,]+?)[[:space:]]*\\(n=([0-9]+)\\)", lhs, perl = TRUE))[[1]]
    if (length(m)) {
      nm <- trimws(sub("[[:space:]]*\\(n=[0-9]+\\)$", "", m))
      ns <- as.integer(sub(".*\\(n=([0-9]+)\\)$", "\\1", m))
      out$group_n <- stats::setNames(ns, nm)
    }
  }
  ml <- lines[grepl("^- Missing rate per sample:", lines)]
  if (length(ml)) {
    v <- regmatches(ml[1], gregexpr("=[0-9.]+%", ml[1]))[[1]]
    if (length(v)) {
      pct <- suppressWarnings(as.numeric(sub("^=([0-9.]+)%$", "\\1", v)))
      pct <- pct[is.finite(pct)]
      if (length(pct)) out$miss_pct <- max(pct)
    }
  }
  out
}

# 无 digest 时的降级构造: params + md + _results CSV
agent_report_digest_from_files <- function(dir, cap) {
  d <- list(
    schema = AGENT_REPORT_DIGEST_SCHEMA,
    generated_at = NA_character_,
    modules = character(0),
    prep = NULL, qc = NULL, de = NULL, enrich = NULL,
    params_echo = NULL, summary_md = NULL, unavailable = c("digest_missing")
  )
  pj <- file.path(dir, "analysis_params.json")
  raw_params <- NULL
  if (file.exists(pj)) {
    raw_params <- tryCatch(jsonlite::fromJSON(pj, simplifyVector = FALSE),
                           error = function(e) NULL)
    if (is.list(raw_params)) {
      d$params_echo <- agent_report_params_echo(raw_params)
      d$modules <- as.character(unlist(raw_params$modules %||% list()))
    }
  }
  md_path <- file.path(dir, "08_summary_report.md")
  if (file.exists(md_path)) {
    md_lines <- tryCatch(readLines(md_path, warn = FALSE, encoding = "UTF-8"),
                         error = function(e) character(0))
    md_lines <- md_lines[!grepl("^- Output directory:", md_lines)]
    md <- paste(md_lines, collapse = intToUtf8(10))
    if (nzchar(md)) {
      md <- agent_redact_text(md)
      md <- substr(md, 1L, cap$max_summary_chars)
      d$summary_md <- md
      parsed <- agent_report_parse_summary(md)
      if (!is.null(parsed$group_n) || is.finite(parsed$miss_pct)) {
        d$prep <- list(group_n = as.list(parsed$group_n),
                       miss_pct = round(parsed$miss_pct, 2))
      }
    }
  }
  res <- file.path(dir, "_results")
  if (dir.exists(res)) {
    d$de <- agent_report_de_from_files(res, raw_params, cap)
    d$enrich <- agent_report_enrich_from_files(res, cap)
  } else {
    d$unavailable <- c(d$unavailable, "no_results_dir")
  }
  d$unavailable <- unique(c(d$unavailable, agent_report_missing_flags(d)))
  d
}

agent_report_missing_flags <- function(d) {
  flags <- character(0)
  if (is.null(d$params_echo)) flags <- c(flags, "params_missing")
  if (is.null(d$summary_md)) flags <- c(flags, "summary_md_missing")
  if (is.null(d$de)) flags <- c(flags, "de_missing")
  if (is.null(d$enrich)) flags <- c(flags, "enrich_missing")
  if (is.null(d$prep) || !length(d$prep$group_n)) flags <- c(flags, "group_n_unavailable")
  if (is.null(d$prep) || !is.finite(d$prep$miss_pct %||% NA_real_))
    flags <- c(flags, "miss_pct_unavailable")
  flags
}

agent_report_de_from_files <- function(res_dir, raw_params, cap) {
  files <- list.files(res_dir, pattern = "^05_de_significant_proteins.*[.]csv$",
                      full.names = TRUE)
  mode <- as.character(raw_params$mode %||% "none")
  merged <- NULL
  pairs <- list()
  for (f in files) {
    df <- agent_report_read_csv(f, cap$max_csv_rows)
    if (is.null(df) || !all(c("Protein.Group", "adj.P.Val") %in% colnames(df))) {
      return(list(mode = mode, n_pairs = 0L, pairs = list(), union_sig = 0L,
                  anova_sig = NA_integer_, anova_ref = NULL, pair_stat = NULL,
                  unavailable = "de_csv_schema"))
    }
    tag <- sub("^05_de_significant_proteins_?", "", sub("[.]csv$", "", basename(f)))
    up <- if ("logFC" %in% colnames(df)) sum(df$logFC > 0, na.rm = TRUE) else NA_integer_
    down <- if ("logFC" %in% colnames(df)) sum(df$logFC < 0, na.rm = TRUE) else NA_integer_
    pairs[[length(pairs) + 1L]] <- list(
      tag = tag, contrast = NA_character_, n_sig = nrow(df),
      n_up = as.integer(up), n_down = as.integer(down),
      top = agent_report_top_de_rows(df, cap$max_table_rows)
    )
    merged <- if (is.null(merged)) df else rbind(merged, df)
  }
  if (is.null(merged)) return(NULL)
  merged <- merged[order(merged$adj.P.Val), , drop = FALSE]
  dup <- duplicated(merged$Protein.Group)
  merged <- merged[!dup, , drop = FALSE]
  anova_sig <- NA_integer_
  af <- file.path(res_dir, "06_multigroup_anova_significant.csv")
  if (file.exists(af)) {
    a <- agent_report_read_csv(af, cap$max_csv_rows)
    if (!is.null(a)) anova_sig <- as.integer(nrow(a))
  }
  pair_stat <- NULL
  pf <- file.path(res_dir, "07_pairwise_contrast_summary.csv")
  if (file.exists(pf)) {
    ps <- agent_report_read_csv(pf, cap$max_csv_rows)
    if (is.data.frame(ps) && nrow(ps)) {
      ps <- utils::head(ps, 10L)
      pair_stat <- lapply(seq_len(nrow(ps)), function(i) as.list(ps[i, , drop = FALSE]))
    }
  }
  list(mode = mode, n_pairs = length(pairs), pairs = pairs,
       union_sig = as.integer(nrow(merged)),
       anova_sig = anova_sig, anova_ref = NULL, pair_stat = pair_stat,
       top = agent_report_top_de_rows(merged, cap$max_table_rows))
}

agent_report_enrich_from_files <- function(res_dir, cap) {
  f <- file.path(res_dir, "06_enrichment_go_kegg.csv")
  if (!file.exists(f)) return(NULL)
  df <- agent_report_read_csv(f, cap$max_csv_rows)
  need <- c("Source", "ID", "Description", "GeneRatio", "p.adjust", "Count")
  if (is.null(df) || !all(need %in% colnames(df)))
    return(list(skipped = FALSE, reason = NULL, sources = character(0), n_sig = NA_integer_,
                n_sig_mapped = NA_integer_, n_bg = NA_integer_, n_terms = 0L,
                top = list(), unavailable = "enrich_table_schema"))
  df <- df[order(df$p.adjust), , drop = FALSE]
  top <- utils::head(df[, need, drop = FALSE], cap$max_terms)
  list(
    skipped = FALSE, reason = NULL, sources = unique(as.character(df$Source)),
    n_sig = NA_integer_, n_sig_mapped = NA_integer_, n_bg = NA_integer_,
    n_terms = as.integer(nrow(df)),
    top = lapply(seq_len(nrow(top)), function(i) {
      row <- lapply(need, function(k) { v <- top[[k]][i]; if (is.factor(v)) v <- as.character(v); v })
      names(row) <- need; row
    })
  )
}

# ---- 对外入口: 读报告目录 ----

agent_report_read <- function(dir, caps = list()) {
  cap <- utils::modifyList(agent_report_default_caps(), caps %||% list())
  out <- list(ok = FALSE, error = NULL, dir = dir, dir_name = basename(dir),
              files = list(), digest = NULL)
  if (!agent_report_is_report(dir)) { out$error <- "report_dir_invalid"; return(out) }
  if (file.access(dir, 4) != 0) { out$error <- "report_dir_unreadable"; return(out) }
  out$files <- agent_report_inventory(dir)
  dg <- NULL
  digest_path <- file.path(dir, "analysis_digest.json")
  if (file.exists(digest_path)) {
    dg <- agent_report_read_digest_json(digest_path)
  }
  if (is.null(dg)) {
    dg <- agent_report_digest_from_files(dir, cap)
  }
  dg$dir_name <- basename(dir)
  dg$unavailable <- unique(c(as.character(dg$unavailable %||% character(0)),
                             agent_report_missing_flags(dg)))
  out$digest <- dg
  out$ok <- TRUE
  out
}

# ---- 快照与上下文文本 ----

agent_snapshot_report <- function(digest) {
  dg <- digest %||% list()
  de <- dg$de
  rep_de <- NULL
  if (!is.null(de)) {
    rep_de <- list(
      mode = as.character(de$mode %||% "none"),
      n_pairs = as.integer(de$n_pairs %||% 0L),
      union_sig = as.integer(de$union_sig %||% 0L),
      sig_up = as.integer(de$sig_up %||% NA_integer_),
      sig_down = as.integer(de$sig_down %||% NA_integer_),
      anova_sig = as.integer(de$anova_sig %||% NA_integer_),
      pairs = lapply(de$pairs %||% list(), function(p) list(
        tag = as.character(p$tag %||% ""), contrast = as.character(p$contrast %||% NA_character_),
        n_sig = as.integer(p$n_sig %||% 0L), n_up = as.integer(p$n_up %||% NA_integer_),
        n_down = as.integer(p$n_down %||% NA_integer_)))
    )
  }
  en <- dg$enrich
  rep_en <- NULL
  if (!is.null(en)) {
    rep_en <- list(
      skipped = isTRUE(en$skipped),
      sources = as.character(en$sources %||% character(0)),
      n_terms = as.integer(en$n_terms %||% 0L),
      n_sig = as.integer(en$n_sig %||% NA_integer_)
    )
  }
  prep <- dg$prep
  rep_prep <- NULL
  if (!is.null(prep)) {
    rep_prep <- list(
      n_samples = as.integer(prep$n_samples %||% NA_integer_),
      n_groups = as.integer(prep$n_groups %||% NA_integer_),
      n_final = as.integer(prep$n_final %||% NA_integer_),
      group_levels = as.character(prep$group_levels %||% character(0)),
      group_n = prep$group_n,
      miss_pct = prep$miss_pct,
      impute_method = prep$impute_method,
      species = prep$species
    )
  }
  list(
    schema = "diann.gui/snapshot/1",
    kind = AGENT_REPORT_SNAPSHOT_KIND,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    report = list(
      dir_name = as.character(dg$dir_name %||% ""),
      generated_at = dg$generated_at %||% NA_character_,
      modules = as.character(dg$modules %||% character(0)),
      params = dg$params_echo,
      prep = rep_prep,
      qc = dg$qc,
      de = rep_de,
      enrich = rep_en,
      unavailable = as.character(dg$unavailable %||% character(0))
    ),
    sources = list(report = "analysis_digest.json / _results/*.csv / 08_summary_report.md")
  )
}

# 把 digest 渲染为紧凑文本; 预算不足时按优先级丢弃 (先产物清单, 再摘要原文)
agent_report_digest_text <- function(digest, max_chars = 16000L) {
  dg <- digest %||% list()
  fmt <- function(x) {
    if (is.null(x) || !length(x)) return("未获取")
    v <- tryCatch(unlist(x, use.names = FALSE), error = function(e) x)
    if (!length(v)) return("未获取")
    paste(as.character(v), collapse = ", ")
  }
  named_num <- function(x) {
    v <- tryCatch(unlist(x), error = function(e) numeric(0))
    stats::setNames(as.numeric(v), names(v))
  }
  prep <- dg$prep %||% list()
  qc <- dg$qc %||% list()
  de <- dg$de %||% list()
  en <- dg$enrich %||% list()
  inv <- dg$files %||% list()
  secs <- list()
  secs[["参数与设计"]] <- paste(vapply(c(
    sprintf("模块: %s", fmt(dg$modules)),
    if (!is.null(dg$params_echo)) sprintf("参数: %s",
      paste(sprintf("%s=%s", names(dg$params_echo),
                    vapply(dg$params_echo, fmt, character(1))), collapse = "; ")) else "参数: 未获取",
    sprintf("样本/分组: %s", if (is.null(prep$n_samples)) "未获取" else
      sprintf("%s 个样本 / %s 组 (%s)", prep$n_samples, prep$n_groups,
              fmt(prep$group_levels))),
    sprintf("每组样本数: %s", if (is.null(prep$group_n)) "未获取" else
      paste(sprintf("%s=%s", names(prep$group_n),
                    vapply(prep$group_n, fmt, character(1))), collapse = ", ")),
    sprintf("保留蛋白: %s", fmt(prep$n_final)),
    sprintf("缺失率: %s%%", fmt(prep$miss_pct)),
    sprintf("插补: %s", fmt(prep$impute_method))
  ), as.character, character(1)), collapse = intToUtf8(10))
  pca <- named_num(qc$pca_var); pca <- pca[is.finite(pca)]
  cv  <- named_num(qc$cv_median)
  det <- named_num(qc$det_sample)
  cr  <- named_num(qc$cor_range); cr <- cr[is.finite(cr)]
  nm_of <- function(v) {
    nm <- names(v)
    if (is.null(nm) || !length(nm)) as.character(seq_along(v)) else nm
  }
  pca_txt <- if (length(pca)) paste(sprintf("%.1f%%", pca), collapse = " / ") else "未获取"
  cv_txt  <- if (length(cv)) paste(sprintf("%s=%.1f%%", nm_of(cv), cv * 100), collapse = ", ") else "未获取"
  det_txt <- if (length(det)) paste(sprintf("%s=%d", nm_of(det), as.integer(det)), collapse = ", ") else "未获取"
  cr_txt  <- if (length(cr) == 2L) paste(sprintf("%.3f", cr), collapse = " ~ ") else "未获取"
  secs[["QC"]] <- if (!length(dg$qc)) "未获取" else paste(c(
    sprintf("PCA 方差: %s", pca_txt),
    sprintf("组内 CV 中位数: %s", cv_txt),
    sprintf("样本相关性范围: %s", cr_txt),
    sprintf("检出蛋白数: %s", det_txt)
  ), collapse = intToUtf8(10))
  secs[["差异结果"]] <- if (!length(de)) "未获取" else paste(c(
    sprintf("模式: %s; 对比数: %s; 显著并集: %s", fmt(de$mode), fmt(de$n_pairs), fmt(de$union_sig)),
    if (!is.null(de$anova_sig) && !is.na(de$anova_sig))
      sprintf("多组全局 F 显著: %s (参考组 %s)", de$anova_sig, fmt(de$anova_ref)) else NULL,
    vapply(de$pairs %||% list(), function(p) {
      s <- sprintf("- %s: 显著 %s (上调 %s / 下调 %s)", fmt(p$contrast), fmt(p$n_sig),
                   fmt(p$n_up), fmt(p$n_down))
      tops <- p$top %||% list()
      if (length(tops)) {
        s <- paste0(s, intToUtf8(10), "  top: ", paste(vapply(tops, function(r)
          sprintf("%s(%s, logFC=%s, adj.P=%s)", fmt(r$Genes %||% r[["Protein.Group"]]),
                  fmt(r[["Protein.Group"]]), fmt(r$logFC), fmt(r[["adj.P.Val"]])),
          character(1)), collapse = "; "))
      }
      s
    }, character(1)),
    if (!is.null(de$pair_stat))
      paste("两两汇总:", paste(vapply(de$pair_stat, function(r)
        paste(sprintf("%s=%s", names(r), vapply(r, fmt, character(1))), collapse = " "),
        character(1)), collapse = " | ")) else NULL
  ), collapse = intToUtf8(10))
  secs[["富集结果"]] <- if (!length(en)) "未获取" else if (isTRUE(en$skipped))
    sprintf("已跳过: %s", fmt(en$reason)) else paste(c(
      sprintf("来源: %s; 条目数: %s; 显著基因: %s", fmt(en$sources), fmt(en$n_terms), fmt(en$n_sig)),
      vapply(en$top %||% list(), function(t) sprintf("- %s (%s, p.adj=%s, count=%s)",
        fmt(t$Description), fmt(t$Source), fmt(t[["p.adjust"]]), fmt(t$Count)),
        character(1))
    ), collapse = intToUtf8(10))
  secs[["缺失项"]] <- fmt(dg$unavailable)
  secs[["产物清单"]] <- if (!length(inv)) "未获取" else paste(c(
    sprintf("data/: %s", fmt(inv$data)),
    sprintf("_results/: %s", fmt(inv$results))
  ), collapse = intToUtf8(10))
  secs[["摘要原文"]] <- if (agent_chr1(dg$summary_md) && nzchar(dg$summary_md))
    as.character(dg$summary_md) else "未获取"
  prio <- c("参数与设计", "QC", "差异结果", "富集结果", "缺失项", "产物清单", "摘要原文")
  acc <- character(0)
  total <- 0L
  for (nm in prio) {
    piece <- paste0("### ", nm, intToUtf8(10), secs[[nm]])
    if (total + nchar(piece) + 2L > max_chars) next
    acc <- c(acc, piece)
    total <- total + nchar(piece) + 2L
  }
  paste(acc, collapse = paste0(intToUtf8(10), intToUtf8(10)))
}
