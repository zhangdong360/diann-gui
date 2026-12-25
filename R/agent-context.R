# ============================================================
# agent-context.R — 会话上下文组装 (按场景注入文档 + 快照 + 规则)
# ============================================================

agent_prompt_version <- function() "2026-12-05.1"
agent_rules_version <- function() "R01-R10/1"

# 分场景预算 (v1.20): 参数审阅保持原值; 报告解读单独放宽
#   system   = 系统提示 + 文档节上限
#   snapshot = 快照 JSON 上限
#   extra    = 【分析结果详解】注入上限 (仅 interpret)
#   user     = 整条 user 消息上限 (含快照 + 规则 + extra + 问题)
agent_context_budget <- function(scenario = "param_review") {
  if (identical(as.character(scenario %||% ""), "interpret")) {
    return(list(system = 16000L, snapshot = 5000L, extra = 16000L, user = 27000L,
                history = 8000L))
  }
  list(system = 18000L, snapshot = 4000L, extra = 0L, user = 16000L, history = 4000L)
}

# 判断提问语言: 有 CJK/非 ASCII 字符按中文, 纯 ASCII 按英文; 无问题时跟随界面语言
agent_question_lang <- function(question) {
  if (is.null(question) || !nzchar(trimws(question))) return(i18n_lang())
  if (grepl("[^ -~]", question)) "zh" else "en"
}

agent_language_note <- function(lang = "zh") {
  if (identical(lang, "en")) {
    "Respond in English only: summary and every message must be written in English."
  } else {
    "请用中文输出 summary 与每条 message。"
  }
}

# v1.20.1: 追问上下文。界面的"追加提问"此前每次都是全新请求 (history 参数在
# agent_context_messages / agent_review_run 里都支持, 但 UI 层从未传), 模型看不到
# 上一轮结论, 会重复自我介绍甚至与上一轮结论矛盾。
# 日志条目形如 list(role="user", text=...) 或 list(role="assistant", interpret=...)。
agent_history_from_log <- function(log, max_turns = 6L, budget = 6000L) {
  if (is.null(log) || !length(log)) return(list())
  keep <- list()
  for (m in rev(log)) {
    if (!is.list(m)) next
    role <- as.character(m$role %||% "")[1]
    if (!nzchar(role) || identical(role, "system")) next
    txt <- m$text %||% m$interpret %||% NULL
    if (is.null(txt) && is.list(m$review)) txt <- m$review$summary %||% NULL
    txt <- if (is.null(txt)) "" else trimws(paste(as.character(txt), collapse = intToUtf8(10)))
    if (!nzchar(txt)) next
    keep <- c(list(list(role = if (identical(role, "assistant")) "assistant" else "user",
                        content = txt)), keep)
    if (length(keep) >= max_turns * 2L) break
  }
  if (!length(keep)) return(list())
  total <- 0L; out <- list()
  for (i in rev(seq_along(keep))) {
    n <- nchar(keep[[i]]$content)
    if (total + n > budget && length(out)) break
    out <- c(list(keep[[i]]), out)
    total <- total + n
  }
  out
}

agent_checks_text <- function(checks) {
  if (is.null(checks) || !is.data.frame(checks) || !nrow(checks)) {
    return("确定性规则结果：无命中。")
  }
  lines <- sprintf("[%s] %s %s | %s | %s",
                   checks$rule_id, checks$severity, checks$field,
                   checks$evidence, checks$message)
  paste(c("确定性规则结果（severity 以此为准，不得改写）：", lines), collapse = intToUtf8(10))
}

# extra: 字符向量或字符 list, 作为【分析结果详解】追加到 user 消息末尾
agent_context_extra_text <- function(extra, budget) {
  if (is.null(extra) || !is.finite(budget$extra) || budget$extra <= 0) return("")
  txt <- if (is.list(extra) && !is.data.frame(extra)) {
    paste(vapply(extra, function(v) paste(as.character(v), collapse = intToUtf8(10)),
                 character(1)),
          collapse = paste0(intToUtf8(10), intToUtf8(10)))
  } else {
    paste(as.character(extra), collapse = intToUtf8(10))
  }
  txt <- trimws(txt)
  if (!nzchar(txt)) return("")
  if (nchar(txt) > budget$extra) txt <- substr(txt, 1L, budget$extra)
  paste0("【分析结果详解】", intToUtf8(10), txt)
}

# 返回 OpenAI 兼容 messages: system(提示+文档) + history + user(快照+规则+extra+问题)
agent_context_messages <- function(scenario = "param_review", snapshot, checks = NULL,
                                   history = list(), question = NULL, lang = NULL,
                                   extra = NULL) {
  bud <- agent_context_budget(scenario)
  if (is.null(lang) || !lang %in% c("zh", "en")) lang <- agent_question_lang(question)
  rules <- agent_context_rules()
  ids <- unique(c(rules$always %||% character(0),
                  rules$scenarios[[scenario]] %||% character(0)))
  sel <- agent_docs_select(ids)
  sys <- agent_system_prompt(scenario)
  if (nzchar(sel$text)) {
    sys <- paste0(sys, intToUtf8(10), intToUtf8(10), "【参数与方法指南】", intToUtf8(10), sel$text)
  }
  sys <- substr(sys, 1L, bud$system)

  snap_label <- if (identical(as.character(scenario), "interpret")) "【报告快照】" else "【参数/作业快照】"
  snap <- substr(as.character(agent_snapshot_json(snapshot)), 1L, bud$snapshot)
  user <- paste0(snap_label, intToUtf8(10), snap)
  if (!is.null(checks)) {
    user <- paste0(user, intToUtf8(10), intToUtf8(10), agent_checks_text(checks))
  }
  ex <- agent_context_extra_text(extra, bud)
  if (nzchar(ex)) {
    user <- paste0(user, intToUtf8(10), intToUtf8(10), ex)
  }
  if (!is.null(question) && nzchar(trimws(question))) {
    user <- paste0(user, intToUtf8(10), intToUtf8(10), "【用户问题】", intToUtf8(10), trimws(question))
  }
  user <- paste0(user, intToUtf8(10), intToUtf8(10),
                 "【输出语言 / Output language】", agent_language_note(lang))
  msgs <- list(list(role = "system", content = sys))
  if (length(history)) msgs <- c(msgs, history)
  msgs <- c(msgs, list(list(role = "user", content = substr(user, 1L, bud$user))))
  msgs
}
