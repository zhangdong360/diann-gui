# ============================================================
# agent-async.R — 异步 HTTP (curl 后台 + 状态文件轮询)
#
# Shiny 单线程: 同步 system2 会冻结会话。这里后台起 curl, 由 reactivePoll
# 读状态文件; 取消/超时用 tools::pskill 结束包装脚本。
# ============================================================

agent_http_launch <- function(cfg, messages, max_tokens = NULL, temperature = NULL,
                              timeout_s = NULL) {
  cfg <- agent_config_normalize(cfg)
  if (!nzchar(cfg$base_url)) return(list(ok = FALSE, error = "no_base_url"))
  if (!agent_http_available()) return(list(ok = FALSE, error = "curl_missing"))
  timeout_s <- timeout_s %||% cfg$timeout_s
  dir <- tempfile("diann_agent_job_")
  dir.create(dir, mode = "0700", showWarnings = FALSE)

  body_file <- file.path(dir, "body.json")
  resp <- file.path(dir, "resp.json")
  writeLines(jsonlite::toJSON(agent_http_body(cfg, messages, max_tokens, temperature),
                              auto_unbox = TRUE, null = "null", digits = NA),
             body_file, useBytes = TRUE)
  Sys.chmod(body_file, mode = "0600")

  headers <- c("Content-Type: application/json", "Accept: application/json")
  if (nzchar(cfg$api_key)) headers <- c(headers, paste0("Authorization: Bearer ", cfg$api_key))
  cfg_file <- agent_curl_config_write(dir, agent_http_endpoint(cfg, "/chat/completions"),
                                      headers, body_file, resp, timeout_s, "POST")

  wrapper <- file.path(dir, "run.sh")
  writeLines(c("#!/bin/sh",
               'echo $$ > "$6"',
               'curl --config "$1" > "$2" 2> "$3"',
               'echo $? > "$4"'), wrapper)
  Sys.chmod(wrapper, mode = "0700")

  handle <- list(
    ok = TRUE, dir = dir, resp = resp,
    code = file.path(dir, "code"), err = file.path(dir, "err"),
    status = file.path(dir, "status"), pid = file.path(dir, "pid"),
    started = Sys.time(), timeout_s = timeout_s
  )
  system2("sh", c(wrapper, cfg_file, handle$code, handle$err, handle$status, handle$pid),
          wait = FALSE, stdout = FALSE, stderr = FALSE)
  handle
}

agent_http_poll <- function(h) {
  if (is.null(h) || !is.list(h) || !file.exists(h$status)) return(list(done = FALSE))
  code <- suppressWarnings(as.integer(agent_read_text(h$code)))
  raw <- list(ok = identical(code, 200L), status = code, text = agent_read_text(h$resp),
              elapsed_ms = round(as.numeric(difftime(Sys.time(), h$started, units = "secs")) * 1000))
  list(done = TRUE, result = agent_http_interpret(raw), elapsed_ms = raw$elapsed_ms)
}

agent_http_cancel <- function(h) {
  if (!is.list(h)) return(invisible(FALSE))
  p <- suppressWarnings(as.integer(agent_read_text(h$pid)))
  if (length(p) && !is.na(p)) try(tools::pskill(p), silent = TRUE)
  invisible(TRUE)
}

agent_http_cleanup <- function(h) {
  if (is.list(h) && nzchar(h$dir %||% "")) unlink(h$dir, recursive = TRUE, force = TRUE)
  invisible(TRUE)
}
