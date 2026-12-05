# ============================================================
# agent-docs.R — 内置参数/下游文档的分节加载
#
# 文档在 inst/agent/docs/*.md, 每节以 "## id" 开头; id 供 context_rules.json 引用。
# 用户后续写"上下文注入指南"= 编辑 docs/*.md 与 context_rules.json, 不改代码。
# ============================================================

agent_inst_path <- function(...) {
  p <- system.file("agent", ..., package = "diann.gui")
  if (nzchar(p)) return(p)
  file.path("inst", "agent", ...)
}

agent_docs_dir <- function() agent_inst_path("docs")

agent_docs_parse <- function(path) {
  if (!file.exists(path)) return(list())
  lines <- readLines(path, warn = FALSE, encoding = "UTF-8")
  idx <- grep("^##[[:space:]]+", lines)
  if (!length(idx)) return(list())
  out <- list()
  for (k in seq_along(idx)) {
    start <- idx[k]
    end <- if (k < length(idx)) idx[k + 1L] - 1L else length(lines)
    header <- sub("^##[[:space:]]+", "", lines[start])
    id <- sub("[[:space:]].*$", "", header)
    body <- if (end > start) paste(lines[(start + 1L):end], collapse = intToUtf8(10)) else ""
    out[[id]] <- list(id = id, title = header, body = trimws(body), file = basename(path))
  }
  out
}

agent_docs_all <- function(dir = agent_docs_dir()) {
  files <- list.files(dir, pattern = "[.]md$", full.names = TRUE)
  if (!length(files)) return(list())
  res <- list()
  for (f in files) {
    sec <- agent_docs_parse(f)
    for (nm in names(sec)) {
      if (is.null(res[[nm]])) res[[nm]] <- sec[[nm]]
    }
  }
  res
}

# 选中的节拼成文本; missing 返回未命中的 id
agent_docs_select <- function(ids, dir = agent_docs_dir()) {
  all <- agent_docs_all(dir)
  ids <- unique(as.character(ids %||% character(0)))
  ids <- ids[nzchar(ids)]
  hit <- ids[ids %in% names(all)]
  txt <- vapply(hit, function(id) {
    s <- all[[id]]
    paste0("### ", s$title, intToUtf8(10), s$body)
  }, character(1))
  list(text = paste(txt, collapse = paste0(intToUtf8(10), intToUtf8(10))), ids = hit,
       missing = setdiff(ids, hit))
}

agent_context_rules_path <- function() agent_inst_path("context_rules.json")

agent_context_rules <- function(path = agent_context_rules_path()) {
  default <- list(version = 2L, always = character(0), scenarios = list(
    param_review = c("diann_core", "fdr", "input", "mods", "enzyme", "peptide", "mass", "output", "convert"),
    qc_review = c("qc_overview", "downstream_preprocess", "downstream_qc"),
    de_review = c("downstream_de", "downstream_enrich"),
    interpret = c("diann_core", "qc_overview", "downstream_preprocess", "downstream_qc",
                  "downstream_de", "downstream_enrich", "downstream_interpret"),
    free_chat = c("diann_core", "qc_overview", "downstream_preprocess", "downstream_de")))
  if (!file.exists(path)) return(default)
  j <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(j)) return(default)
  list(version = j$version %||% 1L,
       always = as.character(unlist(j$always %||% list())),
       scenarios = j$scenarios %||% default$scenarios)
}

agent_system_prompt <- function(scenario = "param_review") {
  sc <- as.character(scenario %||% "param_review")
  p <- agent_inst_path("prompts", sprintf("system.%s.zh.md", sc))
  if (!file.exists(p)) p <- agent_inst_path("prompts", "system.zh.md")
  if (file.exists(p)) {
    return(paste(readLines(p, warn = FALSE, encoding = "UTF-8"), collapse = intToUtf8(10)))
  }
  paste0("你是 diann.gui 的 DIA-NN 参数与结果审阅助手，只做辅助审阅。",
         "只依据给定指南、规则结果与快照作答；输出单个 JSON 对象。")
}
