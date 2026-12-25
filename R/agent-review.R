# ============================================================
# agent-review.R — 一次性审阅编排、schema 校验与原子落盘
# ============================================================

agent_review_id <- function() {
  paste0(format(Sys.time(), "%Y%m%dT%H%M%SZ", tz = "UTC"), "-",
         sprintf("%06d", sample.int(1000000L, 1L)))
}

agent_base_url_host <- function(url) {
  u <- sub("^https?://", "", trimws(url))
  sub("/.*$", "", u)
}

agent_review_findings_rules <- function(checks) {
  if (is.null(checks) || !is.data.frame(checks) || !nrow(checks)) return(list())
  lapply(seq_len(nrow(checks)), function(i) {
    list(rule_id = checks$rule_id[i], severity = checks$severity[i],
         field = checks$field[i], evidence = checks$evidence[i],
         message = checks$message[i], source = "rule")
  })
}

agent_review_findings_model <- function(findings) {
  if (is.null(findings) || !length(findings)) return(list())
  keep <- vapply(findings, is.list, logical(1))
  findings <- findings[keep]
  lapply(findings, function(x) {
    sev <- as.character(x$severity %||% "info")
    if (!sev %in% c("blocker", "warning", "info")) sev <- "info"
    list(rule_id = as.character(x$rule_id %||% "MODEL"), severity = sev,
         field = as.character(x$field %||% ""), evidence = as.character(x$evidence %||% ""),
         message = as.character(x$message %||% ""), source = "model")
  })
}

# 规则与模型 findings 去重: 同一 (rule_id, field) 只留一条,
# 规则条目保留 severity/evidence, 模型解释追加为"模型补充"。
agent_review_merge_findings <- function(rules, model, lang = "zh") {
  prefix <- agent_msg(" 模型补充：", " Model supplement: ", lang)
  out <- rules
  key_of <- function(f) paste(f$rule_id %||% "", f$field %||% "", sep = "|")
  keys <- vapply(out, key_of, character(1))
  for (f in model) {
    k <- key_of(f)
    hit <- match(k, keys)
    if (!is.na(hit)) {
      msg <- as.character(f$message %||% "")
      old <- as.character(out[[hit]]$message %||% "")
      if (nzchar(msg) && !identical(msg, old)) {
        out[[hit]]$message <- paste0(old, prefix, msg)
        out[[hit]]$source <- "rule+model"
      }
    } else {
      out[[length(out) + 1L]] <- f
      keys <- c(keys, k)
    }
  }
  out
}

# 模型输出 -> review 对象; 失败返回 ok=FALSE + error
agent_review_finalize <- function(cfg, snapshot, checks, chat, question = NULL,
                                 lang = NULL) {
  if (is.null(lang) || !lang %in% c("zh", "en")) lang <- cfg$language %||% "zh"
  if (!isTRUE(chat$ok)) {
    return(list(ok = FALSE, error = chat$error %||% "chat_failed",
                message = chat$message %||% "模型调用失败"))
  }
  js <- agent_extract_json(chat$content)
  if (!isTRUE(js$ok)) {
    return(list(ok = FALSE, error = "invalid_json", message = "模型输出不是合法 JSON", raw = chat$content))
  }
  v <- js$value
  if (!is.list(v) || is.null(v$summary) || !is.character(v$summary)) {
    return(list(ok = FALSE, error = "schema", message = "模型输出缺少 summary", raw = chat$content))
  }
  findings <- agent_review_merge_findings(agent_review_findings_rules(checks),
                                          agent_review_findings_model(v$findings), lang)
  list(ok = TRUE, review = list(
    schema = "diann.gui/review/1",
    review_id = agent_review_id(),
    kind = snapshot$kind %||% "draft",
    jobid = snapshot$job$jobid %||% NULL,
    created_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    model = cfg$model,
    base_url_host = agent_base_url_host(cfg$base_url),
    temperature = cfg$temperature,
    prompt_version = agent_prompt_version(),
    rules_version = agent_rules_version(),
    question = if (!is.null(question) && nzchar(trimws(question))) trimws(question) else NULL,
    summary = v$summary,
    findings = findings,
    confidence = as.character(v$confidence %||% "medium"),
    needs_human_review = isTRUE(v$needs_human_review %||% TRUE),
    # v1.20.1: 记录 JSON 是否被容错修补过 (引号/尾逗号/截断)。此前 repaired
    # 只存在于 agent_extract_json 的返回值里, 被 finalize 丢掉, 界面无从知道
    # 结论是"模型写完的"还是"被截断后被补全的"。
    repaired = js$repaired %||% NULL,
    usage = chat$usage,
    elapsed_ms = chat$elapsed_ms
  ))
}

agent_review_run <- function(cfg, snapshot, checks = NULL, scenario = "param_review",
                             question = NULL, history = list(), lang = NULL) {
  cfg <- agent_config_normalize(cfg)
  if (is.null(lang) || !lang %in% c("zh", "en")) lang <- cfg$language %||% "zh"
  if (!nzchar(cfg$base_url)) {
    return(list(ok = FALSE, error = "no_base_url", message = "未配置 base_url"))
  }
  msgs <- agent_context_messages(scenario, snapshot, checks, history, question, lang = lang)
  chat <- agent_http_chat(cfg, msgs, max_tokens = cfg$max_tokens)
  agent_review_finalize(cfg, snapshot, checks, chat, question, lang = lang)
}

agent_review_dir <- function(out_dir = NULL) {
  if (!is.null(out_dir) && length(out_dir) && !is.na(out_dir) && nzchar(out_dir) &&
      dir.exists(out_dir) && file.access(out_dir, 2) == 0) {
    return(file.path(out_dir, "ai_review"))
  }
  file.path(path.expand("~"), ".diann_gui", "ai_reviews")
}

agent_review_save <- function(review, out_dir = NULL) {
  d <- agent_review_dir(out_dir)
  if (!dir.exists(d)) dir.create(d, recursive = TRUE, mode = "0700", showWarnings = FALSE)
  f <- file.path(d, paste0(review$review_id, ".json"))
  tmp <- paste0(f, ".tmp-", Sys.getpid())
  txt <- jsonlite::toJSON(review, auto_unbox = TRUE, null = "null", na = "null",
                          digits = NA, pretty = TRUE)
  writeLines(as.character(txt), tmp, useBytes = TRUE)
  Sys.chmod(tmp, mode = "0600")
  ok <- file.rename(tmp, f)
  if (!isTRUE(ok)) {
    ok <- file.copy(tmp, f, overwrite = TRUE)
    unlink(tmp)
  }
  if (!isTRUE(ok)) stop("审阅记录写入失败: ", f, call. = FALSE)
  f
}

agent_review_list <- function(out_dir = NULL, limit = 20L) {
  d <- agent_review_dir(out_dir)
  if (!dir.exists(d)) return(list())
  files <- list.files(d, pattern = "[.]json$", full.names = TRUE)
  files <- utils::head(files[order(file.info(files)$mtime, decreasing = TRUE)], limit)
  out <- lapply(files, function(f) {
    tryCatch(jsonlite::fromJSON(f, simplifyVector = FALSE), error = function(e) NULL)
  })
  out[!vapply(out, is.null, logical(1))]
}

# ---- v1.20 下游分析报告解读: 结果归一化与 schema 校验 ----

agent_interpret_sections <- function(x) {
  if (is.null(x) || !length(x)) return(list())
  keep <- vapply(x, is.list, logical(1))
  x <- x[keep]
  out <- list()
  for (s in x) {
    t <- trimws(as.character(s$title %||% ""))
    b <- trimws(as.character(s$body %||% ""))
    if (!nzchar(b)) next
    if (!nzchar(t)) t <- "解读"
    if (nchar(b) > 2000L) b <- substr(b, 1L, 2000L)
    out[[length(out) + 1L]] <- list(title = t, body = b)
    if (length(out) >= 8L) break
  }
  out
}

agent_interpret_next_steps <- function(x) {
  if (is.null(x) || !length(x)) return(list())
  v <- vapply(x, function(s) trimws(as.character(s %||% "")), character(1))
  v <- v[nzchar(v)]
  as.list(utils::head(v, 8L))
}

# 解读场景的观察点只允许 info/warning (blocker 语义属于参数审阅)
agent_interpret_findings_model <- function(findings) {
  if (is.null(findings) || !length(findings)) return(list())
  keep <- vapply(findings, is.list, logical(1))
  findings <- findings[keep]
  lapply(findings, function(x) {
    sev <- as.character(x$severity %||% "info")
    if (!sev %in% c("info", "warning")) sev <- "info"
    list(rule_id = as.character(x$rule_id %||% "MODEL"), severity = sev,
         field = as.character(x$field %||% ""), evidence = as.character(x$evidence %||% ""),
         message = as.character(x$message %||% ""), source = "model")
  })
}

agent_interpret_finalize <- function(cfg, snapshot, checks, chat, question = NULL,
                                     lang = NULL, chars_sent = NULL) {
  if (is.null(lang) || !lang %in% c("zh", "en")) lang <- cfg$language %||% "zh"
  if (!isTRUE(chat$ok)) {
    return(list(ok = FALSE, error = chat$error %||% "chat_failed",
                message = chat$message %||% "模型调用失败"))
  }
  js <- agent_extract_json(chat$content)
  if (!isTRUE(js$ok)) {
    return(list(ok = FALSE, error = "invalid_json", message = "模型输出不是合法 JSON",
                raw = chat$content))
  }
  v <- js$value
  if (!is.list(v) || is.null(v$summary) || !is.character(v$summary) ||
      !nzchar(trimws(v$summary))) {
    return(list(ok = FALSE, error = "schema", message = "模型输出缺少 summary",
                raw = chat$content))
  }
  findings <- agent_review_merge_findings(agent_review_findings_rules(checks),
                                          agent_interpret_findings_model(v$findings), lang)
  list(ok = TRUE, interpretation = list(
    schema = "diann.gui/interpretation/1",
    review_id = agent_review_id(),
    kind = as.character(snapshot$kind %||% "report"),
    created_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    model = cfg$model,
    base_url_host = agent_base_url_host(cfg$base_url),
    temperature = cfg$temperature,
    prompt_version = agent_prompt_version(),
    rules_version = agent_downstream_rules_version(),
    digest_generated_at = if (!is.null(snapshot$report)) snapshot$report$generated_at else NULL,
    question = if (!is.null(question) && nzchar(trimws(question))) trimws(question) else NULL,
    summary = trimws(v$summary),
    sections = agent_interpret_sections(v$sections),
    next_steps = agent_interpret_next_steps(v$next_steps),
    findings = findings,
    confidence = as.character(v$confidence %||% "medium"),
    needs_human_review = isTRUE(v$needs_human_review %||% TRUE),
    # v1.20.1: 记录 JSON 是否被容错修补过 (引号/尾逗号/截断)。此前 repaired
    # 只存在于 agent_extract_json 的返回值里, 被 finalize 丢掉, 界面无从知道
    # 结论是"模型写完的"还是"被截断后被补全的"。
    repaired = js$repaired %||% NULL,
    usage = chat$usage,
    elapsed_ms = chat$elapsed_ms,
    chars_sent = if (is.null(chars_sent)) NULL else as.integer(chars_sent)
  ))
}
