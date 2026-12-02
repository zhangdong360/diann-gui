# ============================================================
# agent-config.R — AI 辅助审阅的模型配置 (OpenAI 兼容客户端)
#
# 配置存 ~/.diann_gui/ai_config.json (0600), 不 source R 代码。
# 环境变量优先: DIANN_GUI_AI_KEY / DIANN_GUI_AI_BASE_URL / DIANN_GUI_AI_MODEL。
# 密钥只写不读: 读接口返回明文供请求使用, UI 层必须用 agent_config_masked()。
# ============================================================

agent_config_path <- function() {
  file.path(path.expand("~"), ".diann_gui", "ai_config.json")
}

agent_config_defaults <- function() {
  list(
    base_url = "",
    model = "",
    api_key = "",
    timeout_s = 120,
    max_tokens = 2048L,
    temperature = 0,
    include_job_name = FALSE,
    disable_thinking = TRUE,
    language = "zh"
  )
}

# 仅允许 http(s); 拒绝 file:// 等协议, 防止配置被用来读本地文件
agent_base_url_ok <- function(x) {
  length(x) == 1L && is.character(x) &&
    grepl("^https?://[^[:space:]]+$", trimws(x), perl = TRUE)
}

agent_config_chr <- function(x, default = "") {
  if (is.null(x) || !length(x) || is.na(x[1])) return(default)
  as.character(x[1])
}

agent_config_normalize <- function(cfg) {
  out <- agent_config_defaults()
  if (is.list(cfg)) {
    for (nm in names(out)) {
      if (!is.null(cfg[[nm]])) out[[nm]] <- cfg[[nm]]
    }
  }
  out$base_url <- trimws(agent_config_chr(out$base_url))
  out$model <- trimws(agent_config_chr(out$model))
  out$api_key <- agent_config_chr(out$api_key)
  num <- function(x, default, lo, hi) {
    v <- suppressWarnings(as.numeric(x[1]))
    if (!length(v) || is.na(v) || !is.finite(v)) v <- default
    max(lo, min(hi, v))
  }
  out$timeout_s <- num(out$timeout_s, 120, 5, 600)
  out$max_tokens <- as.integer(num(out$max_tokens, 2048, 64, 32768))
  out$temperature <- num(out$temperature, 0, 0, 2)
  lg <- function(x, default) {
    if (is.logical(x) && length(x) && !is.na(x[1])) isTRUE(x[1]) else default
  }
  out$include_job_name <- lg(out$include_job_name, FALSE)
  out$disable_thinking <- lg(out$disable_thinking, TRUE)
  out$language <- agent_config_chr(out$language, "zh")
  if (!out$language %in% c("zh", "en")) out$language <- "zh"
  out
}

agent_config_read <- function(path = agent_config_path()) {
  cfg <- agent_config_defaults()
  if (file.exists(path)) {
    parsed <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE),
                       error = function(e) NULL)
    if (is.list(parsed)) cfg <- agent_config_normalize(parsed)
  }
  env <- Sys.getenv("DIANN_GUI_AI_KEY", "")
  if (nzchar(env)) cfg$api_key <- env
  env <- Sys.getenv("DIANN_GUI_AI_BASE_URL", "")
  if (nzchar(env)) cfg$base_url <- trimws(env)
  env <- Sys.getenv("DIANN_GUI_AI_MODEL", "")
  if (nzchar(env)) cfg$model <- trimws(env)
  agent_config_normalize(cfg)
}

# 原子写: tmp -> rename; 权限 0600。base_url 非法时拒绝写入。
agent_config_write <- function(cfg, path = agent_config_path()) {
  cfg <- agent_config_normalize(cfg)
  if (!agent_base_url_ok(cfg$base_url)) {
    stop("base_url 必须是 http(s) 地址, 例如 http://127.0.0.1:18080/v1", call. = FALSE)
  }
  dir <- dirname(path)
  if (!dir.exists(dir)) dir.create(dir, recursive = TRUE, mode = "0700", showWarnings = FALSE)
  txt <- jsonlite::toJSON(cfg, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
  tmp <- paste0(path, ".tmp-", Sys.getpid())
  writeLines(txt, tmp, useBytes = TRUE)
  Sys.chmod(tmp, mode = "0600")
  ok <- file.rename(tmp, path)
  if (!isTRUE(ok)) {
    ok <- file.copy(tmp, path, overwrite = TRUE)
    unlink(tmp)
    if (!isTRUE(ok)) stop("配置写入失败: ", path, call. = FALSE)
  }
  invisible(path)
}

# UI 只展示掩码; 请求层才读明文
agent_config_masked <- function(cfg) {
  cfg <- agent_config_normalize(cfg)
  cfg$api_key <- if (nzchar(cfg$api_key)) "****" else ""
  cfg
}

# 连通性自检: /models 列模型 + 一次极短 chat。模型名不符只警告不阻断。
agent_config_test <- function(cfg) {
  cfg <- agent_config_normalize(cfg)
  if (!nzchar(cfg$base_url)) {
    return(list(ok = FALSE, error = "no_base_url", message = "未配置 base_url"))
  }
  if (!agent_base_url_ok(cfg$base_url)) {
    return(list(ok = FALSE, error = "bad_base_url", message = "base_url 必须是 http(s) 地址"))
  }
  if (!agent_http_available()) {
    return(list(ok = FALSE, error = "curl_missing", message = "系统缺少 curl"))
  }
  t0 <- Sys.time()
  models <- tryCatch(agent_http_models(cfg), error = function(e) list(ok = FALSE, ids = character(0)))
  chat <- tryCatch(
    agent_http_chat(cfg, list(list(role = "user", content = "ping")), max_tokens = 8L),
    error = function(e) list(ok = FALSE, error = conditionMessage(e))
  )
  list(
    ok = isTRUE(chat$ok),
    model_match = isTRUE(models$ok) && nzchar(cfg$model) && cfg$model %in% (models$ids %||% character(0)),
    models = utils::head(models$ids %||% character(0), 5L),
    elapsed_ms = round(as.numeric(difftime(Sys.time(), t0, units = "secs")) * 1000),
    error = chat$error %||% NULL,
    message = chat$message %||% NULL
  )
}
