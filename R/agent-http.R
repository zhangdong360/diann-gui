# ============================================================
# agent-http.R — OpenAI 兼容客户端的 HTTP 层 (系统 curl)
#
# 安全: 密钥只写入 0600 的临时 curl 配置文件 (--config), 不出现在命令行,
# 避免共享登录节点上 /proc/<pid>/cmdline 泄露。请求体与响应也用临时文件。
# ============================================================

agent_curl_bin <- function() {
  unname(Sys.which("curl"))
}

agent_http_available <- function() {
  nzchar(agent_curl_bin())
}

agent_http_endpoint <- function(cfg, path) {
  paste0(sub("/+$", "", trimws(cfg$base_url)), path)
}

agent_has_newline <- function(x) {
  any(charToRaw(x) %in% as.raw(c(10L, 13L)))
}

# 请求体 (纯函数, 便于测试)
agent_http_body <- function(cfg, messages, max_tokens = NULL, temperature = NULL) {
  body <- list(
    model = cfg$model,
    messages = messages,
    stream = FALSE,
    max_tokens = as.integer(max_tokens %||% cfg$max_tokens),
    temperature = as.numeric(temperature %||% cfg$temperature)
  )
  if (isTRUE(cfg$disable_thinking)) {
    body$chat_template_kwargs <- list(enable_thinking = FALSE)
  }
  body
}

# curl 配置文件里的双引号转义; 不用反斜杠字面量, 避免源码转义地狱
agent_curl_quote <- function(x) {
  dq <- intToUtf8(34)
  bs <- intToUtf8(92)
  x <- gsub(bs, paste0(bs, bs), x, fixed = TRUE)
  x <- gsub(dq, paste0(bs, dq), x, fixed = TRUE)
  paste0(dq, x, dq)
}

# 写 curl 配置文件 (0600): url/请求方法/headers/输出/write-out/超时
agent_curl_config_write <- function(dir, url, headers, body_file, resp_file,
                                    timeout_s, method = "POST") {
  lines <- c(
    paste0("url = ", agent_curl_quote(url)),
    paste0("request = ", agent_curl_quote(method)),
    vapply(headers, function(h) paste0("header = ", agent_curl_quote(h)), character(1)),
    paste0("write-out = ", agent_curl_quote("%{http_code}")),
    paste0("output = ", agent_curl_quote(resp_file)),
    paste0("max-time = ", as.integer(timeout_s)),
    "silent",
    "show-error"
  )
  if (!is.null(body_file)) {
    lines <- c(lines, paste0("data-binary = ", agent_curl_quote(paste0("@", body_file))))
  }
  cfg <- file.path(dir, "curl.cfg")
  writeLines(lines, cfg, useBytes = TRUE)
  Sys.chmod(cfg, mode = "0600")
  cfg
}

agent_read_text <- function(path) {
  if (!file.exists(path)) return("")
  paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = intToUtf8(10))
}

# 一次 HTTP 调用; 返回 list(ok, status, text, elapsed_ms, error, stderr)
agent_http_call <- function(cfg, url, body, timeout_s, method = "POST", dir = NULL) {
  curl <- agent_curl_bin()
  if (!nzchar(curl)) return(list(ok = FALSE, status = NA_integer_, error = "curl_missing"))
  own <- is.null(dir)
  if (own) {
    dir <- tempfile("diann_agent_")
    dir.create(dir, mode = "0700", showWarnings = FALSE)
  }
  if (own) on.exit(unlink(dir, recursive = TRUE, force = TRUE), add = TRUE)

  body_file <- NULL
  if (identical(method, "POST")) {
    body_file <- file.path(dir, "body.json")
    writeLines(jsonlite::toJSON(body, auto_unbox = TRUE, null = "null", digits = NA),
               body_file, useBytes = TRUE)
    Sys.chmod(body_file, mode = "0600")
  }
  resp_file <- file.path(dir, "resp.json")
  err_file <- file.path(dir, "curl.err")
  headers <- c("Content-Type: application/json", "Accept: application/json")
  if (nzchar(cfg$api_key)) {
    if (agent_has_newline(cfg$api_key)) {
      return(list(ok = FALSE, status = NA_integer_, error = "bad_key"))
    }
    headers <- c(headers, paste0("Authorization: Bearer ", cfg$api_key))
  }
  cfg_file <- agent_curl_config_write(dir, url, headers, body_file, resp_file, timeout_s, method)

  t0 <- Sys.time()
  out <- tryCatch(
    suppressWarnings(system2(curl, c("--config", cfg_file), stdout = TRUE,
                             stderr = err_file, timeout = timeout_s + 15)),
    error = function(e) NULL
  )
  elapsed <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")) * 1000)
  status <- suppressWarnings(as.integer(utils::tail(out, 1)))
  if (!length(out) || is.na(status)) {
    return(list(ok = FALSE, status = NA_integer_, error = "transport",
                elapsed_ms = elapsed, stderr = agent_read_text(err_file)))
  }
  text <- agent_read_text(resp_file)
  list(ok = identical(status, 200L), status = status, text = text,
       elapsed_ms = elapsed, error = if (identical(status, 200L)) NULL else paste0("http_", status),
       stderr = agent_read_text(err_file))
}

# 200 响应 -> content/usage; 思考被截断与空输出分开报错
agent_http_interpret <- function(raw) {
  if (is.null(raw$status) || is.na(raw$status)) {
    return(list(ok = FALSE, error = raw$error %||% "transport", message = "无法连接模型服务"))
  }
  if (!identical(raw$status, 200L)) {
    return(list(ok = FALSE, status = raw$status, error = raw$error,
                message = paste0("模型服务返回 HTTP ", raw$status)))
  }
  j <- tryCatch(jsonlite::fromJSON(raw$text, simplifyVector = FALSE),
                error = function(e) NULL)
  if (!is.list(j)) {
    return(list(ok = FALSE, status = raw$status, error = "invalid_json",
                message = "模型服务返回的不是 JSON"))
  }
  msg <- if (length(j$choices)) j$choices[[1]]$message %||% list() else list()
  content <- as.character(msg$content %||% "")
  reasoning <- as.character(msg$reasoning_content %||% "")
  if (!nzchar(trimws(content))) {
    if (nzchar(reasoning)) {
      return(list(ok = FALSE, status = raw$status, error = "truncated_reasoning",
                  message = "输出被思考内容占满 (content 为空), 请提高 max_tokens"))
    }
    return(list(ok = FALSE, status = raw$status, error = "empty_content",
                message = "模型返回了空内容"))
  }
  list(ok = TRUE, status = raw$status, content = content,
       reasoning_chars = nchar(reasoning), usage = j$usage,
       elapsed_ms = raw$elapsed_ms)
}

agent_http_chat <- function(cfg, messages, max_tokens = NULL, temperature = NULL,
                            timeout_s = NULL) {
  cfg <- agent_config_normalize(cfg)
  if (!nzchar(cfg$base_url)) {
    return(list(ok = FALSE, error = "no_base_url", message = "未配置 base_url"))
  }
  url <- agent_http_endpoint(cfg, "/chat/completions")
  body <- agent_http_body(cfg, messages, max_tokens, temperature)
  raw <- agent_http_call(cfg, url, body, timeout_s %||% cfg$timeout_s)
  # 部分云厂商不认 chat_template_kwargs: 400 时去掉该字段重试一次
  if (!isTRUE(raw$ok) && identical(raw$status, 400L) && isTRUE(cfg$disable_thinking)) {
    body$chat_template_kwargs <- NULL
    raw <- agent_http_call(cfg, url, body, timeout_s %||% cfg$timeout_s)
  }
  agent_http_interpret(raw)
}

agent_http_models <- function(cfg, timeout_s = 10) {
  cfg <- agent_config_normalize(cfg)
  raw <- agent_http_call(cfg, agent_http_endpoint(cfg, "/models"), NULL,
                         timeout_s = timeout_s, method = "GET")
  if (!isTRUE(raw$ok)) {
    return(list(ok = FALSE, ids = character(0), status = raw$status, error = raw$error))
  }
  j <- tryCatch(jsonlite::fromJSON(raw$text, simplifyVector = FALSE),
                error = function(e) NULL)
  ids <- character(0)
  if (is.list(j)) {
    data <- j$data %||% j$models %||% list()
    ids <- vapply(data, function(x) as.character(x$id %||% x$model %||% ""), character(1))
    ids <- ids[nzchar(ids)]
  }
  list(ok = TRUE, ids = ids, status = raw$status)
}

# 修复字符串内未转义的 ASCII 双引号 (模型常把中文引号写成 ")。
# 规则: 处于字符串内, 且该引号后第一个非空白字符不是 , } ] : 或结尾 -> 视为字面引号, 转义为 \"
agent_json_escape_stray_quotes <- function(x) {
  chars <- strsplit(as.character(x), "", fixed = TRUE)[[1]]
  n <- length(chars)
  if (!n) return(x)
  out <- character(0)
  in_str <- FALSE
  i <- 1L
  while (i <= n) {
    ch <- chars[[i]]
    if (in_str && ch == "\\") {
      out <- c(out, ch)
      if (i < n) { out <- c(out, chars[[i + 1L]]); i <- i + 2L } else i <- i + 1L
      next
    }
    if (ch == "\"") {
      if (!in_str) {
        in_str <- TRUE
        out <- c(out, ch)
      } else {
        j <- i + 1L
        while (j <= n && chars[[j]] %in% c(" ", "\t", "\r", "\n")) j <- j + 1L
        closes <- j > n || chars[[j]] %in% c(",", "}", "]", ":")
        if (closes) {
          in_str <- FALSE
          out <- c(out, ch)
        } else {
          out <- c(out, "\\", ch)
        }
      }
      i <- i + 1L
      next
    }
    out <- c(out, ch)
    i <- i + 1L
  }
  paste(out, collapse = "")
}

# 被 max_tokens 截断时补齐未闭合字符串与括号
agent_json_close_truncated <- function(x) {
  y <- sub("[,[:space:]]+$", "", as.character(x), perl = TRUE)
  chars <- strsplit(y, "", fixed = TRUE)[[1]]
  n <- length(chars)
  if (!n) return(y)
  in_str <- FALSE
  stack <- character(0)
  i <- 1L
  while (i <= n) {
    ch <- chars[[i]]
    if (in_str) {
      if (ch == "\\") { i <- i + 2L; next }
      if (ch == "\"") in_str <- FALSE
    } else if (ch == "\"") {
      in_str <- TRUE
    } else if (ch %in% c("{", "[")) {
      stack <- c(stack, ch)
    } else if (ch %in% c("}", "]")) {
      if (length(stack)) stack <- stack[-length(stack)]
    }
    i <- i + 1L
  }
  if (in_str) y <- paste0(y, "\"")
  if (length(stack)) {
    closed <- rev(ifelse(stack == "{", "}", "]"))
    y <- paste0(y, paste(closed, collapse = ""))
  }
  y
}

# 从模型输出里取 JSON: 去代码围栏 -> 切片 -> 容错修复 (引号/尾逗号/截断)
agent_extract_json <- function(text) {
  x <- trimws(as.character(text %||% ""))
  if (!nzchar(x)) return(list(ok = FALSE, error = "empty"))
  bt <- intToUtf8(96)
  fence <- paste0(bt, bt, bt)
  x <- sub(paste0("^", fence, "(?:json)?[[:space:]]*"), "", x, perl = TRUE)
  x <- sub(paste0("[[:space:]]*", fence, "$"), "", x, perl = TRUE)
  try_parse <- function(s) {
    tryCatch(list(ok = TRUE, value = jsonlite::fromJSON(s, simplifyVector = FALSE)),
             error = function(e) list(ok = FALSE, error = conditionMessage(e)))
  }
  r <- try_parse(x)
  if (isTRUE(r$ok)) return(r)
  a <- regexpr("{", x, fixed = TRUE)
  b <- max(gregexpr("}", x, fixed = TRUE)[[1]])
  cand <- x
  if (a > 0 && b > a) cand <- substr(x, a, b)
  r <- try_parse(cand)
  if (isTRUE(r$ok)) return(r)
  q <- agent_json_escape_stray_quotes(cand)
  r <- try_parse(q)
  if (isTRUE(r$ok)) return(list(ok = TRUE, value = r$value, repaired = "quotes"))
  q2 <- gsub(",[[:space:]]*([}\\]])", "\\1", q, perl = TRUE)
  r <- try_parse(q2)
  if (isTRUE(r$ok)) return(list(ok = TRUE, value = r$value, repaired = "quotes+commas"))
  q3 <- agent_json_close_truncated(q2)
  r <- try_parse(q3)
  if (isTRUE(r$ok)) return(list(ok = TRUE, value = r$value, repaired = "quotes+commas+close"))
  list(ok = FALSE, error = r$error %||% "invalid_json", raw = substr(x, 1, 500))
}
