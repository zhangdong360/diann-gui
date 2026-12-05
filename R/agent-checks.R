# ============================================================
# agent-checks.R — 确定性参数审阅规则 (中英双语)
#
# 规则先于模型执行: 模型只解释规则命中与数据, 不负责判定。
# 输出 data.frame(rule_id, severity, field, evidence, message)。
# 留空 = DIA-NN 自动, 一律不报 blocker, 只给 info。
# lang: "zh" | "en" — 规则消息随输出语言切换。
# ============================================================

agent_findings_empty <- function() {
  data.frame(rule_id = character(0), severity = character(0), field = character(0),
             evidence = character(0), message = character(0), stringsAsFactors = FALSE)
}

agent_finding <- function(rule_id, severity, field, evidence, message) {
  data.frame(rule_id = rule_id, severity = severity, field = field,
             evidence = evidence, message = message, stringsAsFactors = FALSE)
}

agent_msg <- function(zh, en, lang = "zh") {
  if (identical(lang, "en")) en else zh
}

agent_num1 <- function(x) length(x) == 1L && is.numeric(x) && is.finite(x)
agent_chr1 <- function(x) length(x) == 1L && !is.na(x) && nzchar(trimws(as.character(x)))

agent_fmt <- function(x) format(x, trim = TRUE, scientific = FALSE)

agent_ev <- function(...) {
  kv <- list(...)
  if (!length(kv)) return("")
  vals <- vapply(kv, function(v) {
    if (length(v) == 0) return("")
    paste(format(v, trim = TRUE), collapse = ",")
  }, character(1))
  paste0(names(kv), "=", vals, collapse = "; ")
}

agent_check_mod_rows <- function(rows, label_zh, label_en, rule_id, lang = "zh") {
  out <- list()
  if (!length(rows)) return(out)
  label <- agent_msg(label_zh, label_en, lang)
  for (i in seq_along(rows)) {
    r <- rows[[i]]
    if (is.null(r) || !length(r)) next
    r <- trimws(as.character(r))
    if (!any(nzchar(r))) next
    if (!all(nzchar(r))) {
      out[[length(out) + 1L]] <- agent_finding(
        rule_id, "warning", sprintf("%s_row_%d", label_en, i),
        agent_ev(row = paste(r, collapse = ",")),
        agent_msg(
          sprintf("第 %d 行%s未填完整 (名称/质量/位点需同时填写), DIA-NN 会忽略该行或报错。", i, label_zh),
          sprintf("Row %d of %s is incomplete (name/mass/sites must all be filled); DIA-NN will ignore it or fail.", i, label_en),
          lang))
    } else if (!is.finite(suppressWarnings(as.numeric(r[2])))) {
      out[[length(out) + 1L]] <- agent_finding(
        rule_id, "warning", sprintf("%s_row_%d", label_en, i),
        agent_ev(mass = r[2]),
        agent_msg(
          sprintf("第 %d 行%s的质量 %s 不是数值。", i, label_zh, r[2]),
          sprintf("The mass %s in row %d of %s is not numeric.", r[2], i, label_en),
          lang))
    }
  }
  out
}

agent_rule_r01 <- function(p, lang = "zh") {
  qv <- p$qvalue
  if (!agent_num1(qv)) {
    return(agent_finding("R01", "info", "qvalue", "qvalue=NA",
      agent_msg("未显式设置前体 FDR, 将使用 DIA-NN 自动值 (通常 0.01)。",
                "Precursor FDR is not set explicitly; DIA-NN will use its automatic value (usually 0.01).",
                lang)))
  }
  if (qv <= 0 || qv > 0.05) {
    return(agent_finding("R01", "warning", "qvalue", agent_ev(qvalue = qv),
      agent_msg(sprintf("前体 FDR 为 %s, 超出建议范围 (0, 0.05], 假阳性风险偏高。", agent_fmt(qv)),
                sprintf("Precursor FDR is %s, outside the recommended range (0, 0.05]; false-positive risk is elevated.", agent_fmt(qv)),
                lang)))
  }
  agent_findings_empty()
}

agent_rule_r02 <- function(p, lang = "zh") {
  qv <- p$qvalue
  if (!agent_num1(qv)) return(agent_findings_empty())
  others <- c(quant_qvalue = p$quant_qvalue,
              protein_quant_qvalue = p$protein_quant_qvalue,
              matrix_qvalue = p$matrix_qvalue)
  bad <- names(others)[vapply(others, function(x) agent_num1(x) && x > qv, logical(1))]
  if (!length(bad)) return(agent_findings_empty())
  agent_finding("R02", "warning", bad[1],
    agent_ev(qvalue = qv, quant_qvalue = p$quant_qvalue,
             protein_quant_qvalue = p$protein_quant_qvalue,
             matrix_qvalue = p$matrix_qvalue),
    agent_msg(sprintf("定量层 FDR (%s) 大于前体 FDR (%s), 过滤顺序与预期不一致。",
                      paste(bad, collapse = ","), agent_fmt(qv)),
              sprintf("Quantification-level FDR (%s) exceeds precursor FDR (%s); the filtering order is inconsistent.",
                      paste(bad, collapse = ","), agent_fmt(qv)),
              lang))
}

agent_rule_r03 <- function(p, lang = "zh") {
  if (!nz_str(p$lib) && length(p$fastas %||% character(0)) == 0) {
    return(agent_finding("R03", "blocker", "lib",
      agent_ev(lib = "", fastas = "0"),
      agent_msg("光谱库与 FASTA 均未提供, DIA-NN 无法搜库或建库, 作业会直接失败。",
                "Neither a spectral library nor a FASTA file is provided; DIA-NN cannot search or build a library, and the job will fail.",
                lang)))
  }
  agent_findings_empty()
}

agent_rule_r04 <- function(p, lang = "zh") {
  out <- list()
  gen <- isTRUE(p$gen_spec_lib)
  outlib <- if (agent_chr1(p$out_lib)) trimws(as.character(p$out_lib)) else ""
  if (gen && length(p$fastas %||% character(0)) == 0) {
    out[[1]] <- agent_finding("R04", "warning", "gen_spec_lib",
      agent_ev(gen_spec_lib = TRUE, fastas = "0"),
      agent_msg("勾选了生成谱图库, 但没有提供 FASTA, 无法建库。",
                "Library generation is enabled but no FASTA file is provided, so no library can be built.",
                lang))
  }
  if (!gen && nzchar(outlib)) {
    out[[length(out) + 1L]] <- agent_finding("R04", "warning", "out_lib",
      agent_ev(out_lib = outlib, gen_spec_lib = FALSE),
      agent_msg("填写了输出谱库路径但没有勾选 gen-spec-lib, 不会生成谱库。",
                "An output library path is set but gen-spec-lib is not enabled; no library will be generated.",
                lang))
  }
  out
}

agent_rule_r05 <- function(p, lang = "zh") {
  c(agent_check_mod_rows(p$var_mod_rows, "可变修饰", "variable modification", "R05", lang),
    agent_check_mod_rows(p$fixed_mod_rows, "固定修饰", "fixed modification", "R05", lang))
}

agent_rule_r06 <- function(p, lang = "zh") {
  if (isTRUE(p$use_cut) && nz_str(p$lib)) {
    return(agent_finding("R06", "info", "cut",
      agent_ev(use_cut = TRUE, cut = p$cut, lib = "provided"),
      agent_msg("使用光谱库时酶切参数通常不生效, 酶信息来自库本身; 仅在 FASTA 搜索时才有意义。",
                "With a spectral library, enzyme settings usually have no effect because the enzyme is defined in the library; they matter only for FASTA search.",
                lang)))
  }
  agent_findings_empty()
}

agent_rule_r07 <- function(p, lang = "zh") {
  out <- list()
  if (agent_num1(p$min_pep_len) && agent_num1(p$max_pep_len) && p$min_pep_len > p$max_pep_len) {
    out[[length(out) + 1L]] <- agent_finding("R07", "warning", "min_pep_len",
      agent_ev(min_pep_len = p$min_pep_len, max_pep_len = p$max_pep_len),
      agent_msg("最小肽长大于最大肽长, 过滤条件矛盾。",
                "Minimum peptide length exceeds maximum peptide length; the filters conflict.",
                lang))
  }
  for (f in c("min_pep_len", "max_pep_len")) {
    v <- p[[f]]
    if (agent_num1(v) && (v < 5 || v > 50)) {
      out[[length(out) + 1L]] <- agent_finding("R07", "warning", f, agent_ev(v),
        agent_msg(sprintf("肽段长度 %s 超出常见范围 5-50。", agent_fmt(v)),
                  sprintf("Peptide length %s is outside the usual range 5-50.", agent_fmt(v)),
                  lang))
    }
  }
  if (agent_num1(p$missed_cleavages) && p$missed_cleavages > 3) {
    out[[length(out) + 1L]] <- agent_finding("R07", "warning", "missed_cleavages",
      agent_ev(missed_cleavages = p$missed_cleavages),
      agent_msg("漏切位点数偏大 (常见 0-3), 会增加搜索空间并降低灵敏度。",
                "Missed cleavages is large (usual 0-3); this enlarges the search space and reduces sensitivity.",
                lang))
  }
  if (agent_num1(p$min_pr_charge) && agent_num1(p$max_pr_charge) &&
      p$min_pr_charge > p$max_pr_charge) {
    out[[length(out) + 1L]] <- agent_finding("R07", "warning", "min_pr_charge",
      agent_ev(min_pr_charge = p$min_pr_charge, max_pr_charge = p$max_pr_charge),
      agent_msg("前体电荷下限大于上限。", "Minimum precursor charge exceeds the maximum.", lang))
  }
  if (agent_num1(p$min_pr_mz) && agent_num1(p$max_pr_mz) && p$min_pr_mz > p$max_pr_mz) {
    out[[length(out) + 1L]] <- agent_finding("R07", "warning", "min_pr_mz",
      agent_ev(min_pr_mz = p$min_pr_mz, max_pr_mz = p$max_pr_mz),
      agent_msg("前体 m/z 下限大于上限。", "Minimum precursor m/z exceeds the maximum.", lang))
  }
  out
}

agent_rule_r08 <- function(p, lang = "zh") {
  out <- list()
  if (agent_num1(p$mass_acc) && (p$mass_acc < 0 || p$mass_acc > 100)) {
    out[[length(out) + 1L]] <- agent_finding("R08", "warning", "mass_acc",
      agent_ev(mass_acc = p$mass_acc),
      agent_msg("mass-acc 超出常见范围 (10-50 ppm), 请确认单位与仪器。",
                "mass-acc is outside the usual range (10-50 ppm); check the unit and instrument.",
                lang))
  }
  if (agent_num1(p$window) && (p$window < 0 || p$window > 50)) {
    out[[length(out) + 1L]] <- agent_finding("R08", "warning", "window",
      agent_ev(window = p$window),
      agent_msg("提取窗口超出常见范围 (5-20), 请确认仪器与采集方法。",
                "Extraction window is outside the usual range (5-20); check the instrument and acquisition method.",
                lang))
  }
  out
}

agent_rule_r09 <- function(p, lang = "zh") {
  out <- list()
  od <- if (agent_chr1(p$out_dir)) trimws(as.character(p$out_dir)) else ""
  rn <- if (agent_chr1(p$report_name)) trimws(as.character(p$report_name)) else ""
  if (!nzchar(od)) {
    out[[length(out) + 1L]] <- agent_finding("R09", "info", "out_dir", "out_dir=",
      agent_msg("尚未选择输出目录。", "No output directory has been selected.", lang))
  } else if (dir.exists(od) && file.access(od, 2) != 0) {
    out[[length(out) + 1L]] <- agent_finding("R09", "blocker", "out_dir", agent_ev(out_dir = od),
      agent_msg("输出目录存在但当前用户不可写, 作业会失败。",
                "The output directory exists but is not writable by the current user; the job will fail.",
                lang))
  } else if (!dir.exists(od)) {
    out[[length(out) + 1L]] <- agent_finding("R09", "info", "out_dir", agent_ev(out_dir = od),
      agent_msg("输出目录尚不存在, 提交前请确认 DIA-NN 可创建或先手动创建。",
                "The output directory does not exist yet; create it manually or confirm DIA-NN can create it.",
                lang))
  }
  if (nzchar(od) && nzchar(rn)) {
    target <- file.path(od, paste0(rn, ".tsv"))
    if (file.exists(target)) {
      out[[length(out) + 1L]] <- agent_finding("R09", "warning", "report_name",
        agent_ev(report = basename(target)),
        agent_msg("同名主报告已存在, 提交时会先归档为 .pre_<时间戳>.tsv, 请确认不会覆盖需要保留的结果。",
                  "A report with the same name already exists; it will be archived as .pre_<timestamp>.tsv before submission.",
                  lang))
    }
  }
  out
}

agent_rule_r10 <- function(p, lang = "zh") {
  if (!isTRUE(p$convert_only)) return(agent_findings_empty())
  set_vals <- c(
    qvalue = p$qvalue, quant_qvalue = p$quant_qvalue,
    protein_quant_qvalue = p$protein_quant_qvalue, matrix_qvalue = p$matrix_qvalue,
    mass_acc = p$mass_acc, window = p$window,
    min_pep_len = p$min_pep_len, max_pep_len = p$max_pep_len
  )
  hit <- names(set_vals)[vapply(set_vals, agent_num1, logical(1))]
  mods <- length(p$var_mod_rows %||% list()) + length(p$fixed_mod_rows %||% list())
  if (length(hit) || mods > 0) {
    return(agent_finding("R10", "info", "convert_only",
      agent_ev(convert_only = TRUE,
               analysis_params = paste(c(hit, if (mods) "mods" else NULL), collapse = ",")),
      agent_msg("当前为 RAW 转 DIA 模式, 前体 FDR、修饰等分析参数会被忽略。",
                "The job is in RAW-to-DIA conversion mode; analysis parameters such as precursor FDR and modifications are ignored.",
                lang)))
  }
  agent_findings_empty()
}

AGENT_RULE_IDS <- c("R01", "R02", "R03", "R04", "R05", "R06", "R07", "R08", "R09", "R10")

agent_checks_run <- function(p, lang = "zh") {
  lang <- if (identical(lang, "en")) "en" else "zh"
  fns <- list(agent_rule_r01, agent_rule_r02, agent_rule_r03, agent_rule_r04,
              agent_rule_r05, agent_rule_r06, agent_rule_r07, agent_rule_r08,
              agent_rule_r09, agent_rule_r10)
  norm <- function(x) {
    if (is.data.frame(x)) return(x)
    if (is.list(x) && length(x)) {
      keep <- x[vapply(x, is.data.frame, logical(1))]
      if (length(keep)) return(do.call(rbind, keep))
    }
    agent_findings_empty()
  }
  res <- lapply(fns, function(f) {
    tryCatch(norm(f(p, lang)), error = function(e) agent_findings_empty())
  })
  res <- res[vapply(res, function(d) is.data.frame(d) && nrow(d) > 0, logical(1))]
  if (!length(res)) return(agent_findings_empty())
  out <- do.call(rbind, res)
  lv <- c("blocker", "warning", "info")
  out$severity <- factor(out$severity, levels = lv)
  out <- out[order(out$severity, out$rule_id), , drop = FALSE]
  out$severity <- as.character(out$severity)
  rownames(out) <- NULL
  out
}

agent_checks_public <- function(checks) {
  if (is.null(checks) || !nrow(checks)) return(list())
  lapply(seq_len(nrow(checks)), function(i) as.list(checks[i, , drop = FALSE]))
}

# ---- v1.20 下游分析报告解读: 确定性观察规则 (D01-D06) ----

AGENT_DOWNSTREAM_RULE_IDS <- c("D01", "D02", "D03", "D04", "D05", "D06")

agent_downstream_rules_version <- function() "D01-D06/1"

AGENT_DOWNSTREAM_THRESHOLDS <- list(
  proteins_final_warn = 1000, proteins_final_info = 1500,
  miss_pct_warn = 25, miss_pct_info = 15,
  sig_share_warn = 0.40, sig_share_info = 0.25,
  min_group_n = 3L
)

agent_dg_num <- function(x) {
  if (is.null(x) || !length(x)) return(NA_real_)
  v <- suppressWarnings(as.numeric(x[[1]]))
  if (is.finite(v)) v else NA_real_
}

agent_drule_d01 <- function(d, lang) {
  n <- agent_dg_num(d$prep$n_final)
  if (!is.finite(n)) return(agent_findings_empty())
  th <- AGENT_DOWNSTREAM_THRESHOLDS
  sev <- if (n < th$proteins_final_warn) "warning" else
    if (n < th$proteins_final_info) "info" else NULL
  if (is.null(sev)) return(agent_findings_empty())
  agent_finding("D01", sev, "proteins_final", sprintf("proteins_final=%d", as.integer(n)),
                agent_msg(
                  sprintf("保留蛋白数偏少 (%d): 过滤阈值可能过严或上样量/采集受限, 差异与富集的检验力有限。", as.integer(n)),
                  sprintf("Few proteins retained (%d): filtering may be too strict or loading/LC limited; differential and enrichment power is limited.", as.integer(n)),
                  lang))
}

agent_drule_d02 <- function(d, lang) {
  de <- d$de
  en <- d$enrich
  msgs <- character(0)
  if (is.null(de)) {
    msgs <- c(msgs, agent_msg("未执行差异分析模块, 无法给出差异蛋白结论。",
                              "Differential analysis was not run; no DE conclusions.", lang))
  }
  if (is.null(en)) {
    msgs <- c(msgs, agent_msg("未执行功能富集模块, 无法给出通路/功能结论。",
                              "Enrichment was not run; no pathway conclusions.", lang))
  } else if (isTRUE(en$skipped)) {
    reason <- as.character(en$reason %||% "")
    msgs <- c(msgs, agent_msg(sprintf("功能富集已跳过: %s", reason),
                              sprintf("Enrichment skipped: %s", reason), lang))
  }
  if (!length(msgs)) return(agent_findings_empty())
  mods <- as.character(unlist(d$modules %||% list()))
  agent_finding("D02", "info", "modules", paste(mods, collapse = ","),
                paste(msgs, collapse = " "))
}

agent_drule_d03 <- function(d, lang) {
  mp <- agent_dg_num(d$prep$miss_pct)
  if (!is.finite(mp)) return(agent_findings_empty())
  th <- AGENT_DOWNSTREAM_THRESHOLDS
  sev <- if (mp > th$miss_pct_warn) "warning" else
    if (mp >= th$miss_pct_info) "info" else NULL
  if (is.null(sev)) return(agent_findings_empty())
  agent_finding("D03", sev, "missingness", sprintf("miss_pct=%.1f%%", mp),
                agent_msg(
                  sprintf("缺失率偏高 (%.1f%%): 插补会显著影响定量, 差异结果需谨慎解读。", mp),
                  sprintf("High missingness (%.1f%%): imputation materially affects quantification; interpret DE cautiously.", mp),
                  lang))
}

agent_drule_d04 <- function(d, lang) {
  if (is.null(d$de)) return(agent_findings_empty())
  total <- agent_dg_num(d$de$union_sig)
  if (!is.finite(total)) {
    total <- sum(vapply(d$de$pairs %||% list(), function(p) agent_dg_num(p$n_sig),
                        numeric(1)), na.rm = TRUE)
  }
  if (!is.finite(total) || total > 0) return(agent_findings_empty())
  lf <- agent_dg_num(d$params_echo$de_logFC_cutoff)
  pv <- agent_dg_num(d$params_echo$de_pval_cutoff)
  ev <- sprintf("sig_total=0 (logFC=%s, p=%s)",
                if (is.finite(lf)) sprintf("%.2f", lf) else "未获取",
                if (is.finite(pv)) sprintf("%.3f", pv) else "未获取")
  agent_finding("D04", "info", "significant", ev,
                agent_msg(
                  "未检出显著差异蛋白: 可能是效应量小/样本量不足, 也可能是阈值过严; 可适当放宽 logFC 或 P 值阈值后复核。",
                  "No significant proteins: small effects or sample size, or thresholds too strict; consider relaxing logFC/P cutoffs and re-checking.",
                  lang))
}

agent_drule_d05 <- function(d, lang) {
  if (is.null(d$de)) return(agent_findings_empty())
  n <- agent_dg_num(d$prep$n_final)
  s <- agent_dg_num(d$de$union_sig)
  if (!is.finite(n) || !is.finite(s) || n <= 0) return(agent_findings_empty())
  share <- s / n
  th <- AGENT_DOWNSTREAM_THRESHOLDS
  sev <- if (share > th$sig_share_warn) "warning" else
    if (share >= th$sig_share_info) "info" else NULL
  if (is.null(sev)) return(agent_findings_empty())
  agent_finding("D05", sev, "significant_share",
                sprintf("%d/%d (%.1f%%)", as.integer(s), as.integer(n), share * 100),
                agent_msg(
                  sprintf("显著蛋白占比偏高 (%.1f%%): 需排除归一化/批次/污染导致的系统性差异, 或确认是强生物学效应。", share * 100),
                  sprintf("High fraction of significant proteins (%.1f%%): rule out normalization/batch/contamination artifacts, or confirm a strong biological effect.", share * 100),
                  lang))
}

agent_drule_d06 <- function(d, lang) {
  g <- d$prep$group_n
  ng <- agent_dg_num(d$prep$n_groups)
  bad <- character(0)
  if (length(g)) {
    for (nm in names(g)) {
      v <- agent_dg_num(g[[nm]])
      if (is.finite(v) && v < AGENT_DOWNSTREAM_THRESHOLDS$min_group_n) {
        bad <- c(bad, sprintf("%s(n=%d)", nm, as.integer(v)))
      }
    }
  }
  if (length(bad)) {
    return(agent_finding("D06", "warning", "groups", paste(bad, collapse = ", "),
                         agent_msg(
                           sprintf("存在小样本组 (%s): limma 经验贝叶斯在小样本下收缩不足, 差异结果检验力与稳定性有限。", paste(bad, collapse = ", ")),
                           sprintf("Small groups (%s): limma empirical Bayes shrinkage is weak with small n; DE results have limited power/stability.", paste(bad, collapse = ", ")),
                           lang)))
  }
  if (is.finite(ng) && ng < 2) {
    return(agent_finding("D06", "warning", "groups", sprintf("n_groups=%d", as.integer(ng)),
                         agent_msg("分组数不足 2 组, 无法做组间比较。",
                                   "Fewer than 2 groups; no between-group comparison is possible.", lang)))
  }
  agent_findings_empty()
}

# digest -> 确定性观察点; 字段缺失时跳过对应规则 (不误报)
agent_checks_downstream <- function(digest, lang = "zh") {
  lang <- if (identical(lang, "en")) "en" else "zh"
  d <- digest %||% list()
  fns <- list(agent_drule_d01, agent_drule_d02, agent_drule_d03,
              agent_drule_d04, agent_drule_d05, agent_drule_d06)
  norm <- function(x) {
    if (is.data.frame(x)) return(x)
    if (is.list(x) && length(x)) {
      keep <- x[vapply(x, is.data.frame, logical(1))]
      if (length(keep)) return(do.call(rbind, keep))
    }
    agent_findings_empty()
  }
  res <- lapply(fns, function(f) tryCatch(norm(f(d, lang)), error = function(e) agent_findings_empty()))
  res <- res[vapply(res, function(x) is.data.frame(x) && nrow(x) > 0, logical(1))]
  if (!length(res)) return(agent_findings_empty())
  out <- do.call(rbind, res)
  lv <- c("blocker", "warning", "info")
  out$severity <- factor(out$severity, levels = lv)
  out <- out[order(out$severity, out$rule_id), , drop = FALSE]
  out$severity <- as.character(out$severity)
  rownames(out) <- NULL
  out
}
