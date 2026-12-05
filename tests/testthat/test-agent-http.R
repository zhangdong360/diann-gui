# agent-http: 请求体、curl 配置、JSON 提取、响应解释

test_that("请求体默认带关闭思考参数, 关掉后不带", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$disable_thinking <- TRUE
  b <- diann.gui:::agent_http_body(cfg, list(list(role = "user", content = "hi")))
  expect_false(is.null(b$chat_template_kwargs))
  expect_false(isTRUE(b$chat_template_kwargs$enable_thinking))
  cfg$disable_thinking <- FALSE
  b <- diann.gui:::agent_http_body(cfg, list(list(role = "user", content = "hi")))
  expect_null(b$chat_template_kwargs)
})

test_that("curl 配置为 0600 且包含密钥, 命令行只带配置文件", {
  skip_on_os("windows")
  d <- tempfile()
  dir.create(d)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  key <- "sk-secret"
  cfg_file <- diann.gui:::agent_curl_config_write(
    d, "http://127.0.0.1:18080/v1/chat/completions",
    c("Content-Type: application/json", paste0("Authorization: Bearer ", key)),
    NULL, file.path(d, "resp.json"), 10)
  txt <- readLines(cfg_file, warn = FALSE)
  expect_true(any(grepl(key, txt, fixed = TRUE)))
  expect_equal(bitwAnd(as.integer(file.info(cfg_file)$mode), 511L), 384L)
})

test_that("JSON 提取容忍代码围栏与前后废话", {
  fence <- intToUtf8(96)
  txt <- paste0(fence, fence, fence, "json", intToUtf8(10), '{"a": 1}', intToUtf8(10), fence, fence, fence)
  r <- diann.gui:::agent_extract_json(txt)
  expect_true(r$ok)
  expect_equal(r$value$a, 1)
  r2 <- diann.gui:::agent_extract_json("说明文字 {\"b\": 2} 结尾")
  expect_true(r2$ok)
})

test_that("响应解释区分正常/空内容/思考占满/HTTP 错误", {
  ok_body <- jsonlite::toJSON(list(choices = list(list(message = list(content = '{"x":1}', reasoning_content = "")))), auto_unbox = TRUE)
  r <- diann.gui:::agent_http_interpret(list(status = 200L, text = as.character(ok_body), elapsed_ms = 10))
  expect_true(r$ok)
  expect_equal(r$content, '{"x":1}')

  think <- jsonlite::toJSON(list(choices = list(list(message = list(content = "", reasoning_content = "思考中")))), auto_unbox = TRUE)
  r <- diann.gui:::agent_http_interpret(list(status = 200L, text = as.character(think), elapsed_ms = 10))
  expect_false(r$ok)
  expect_equal(r$error, "truncated_reasoning")

  r <- diann.gui:::agent_http_interpret(list(status = 401L, text = "", elapsed_ms = 5))
  expect_false(r$ok)
  expect_equal(r$status, 401L)
})

test_that("agent_extract_json: 修复字符串内未转义引号", {
  raw <- '{"summary":"部分"差异蛋白"可能","confidence":"medium"}'
  r <- diann.gui:::agent_extract_json(raw)
  expect_true(r$ok)
  expect_match(r$value$summary, "差异蛋白")
})

test_that("agent_extract_json: 修复尾逗号与截断 JSON", {
  r1 <- diann.gui:::agent_extract_json('{"summary":"x","sections":[{"title":"A","body":"b"},]}')
  expect_true(r1$ok)
  expect_identical(r1$value$sections[[1]]$body, "b")
  r2 <- diann.gui:::agent_extract_json('{"summary":"x","sections":[{"title":"A","body":"b"')
  expect_true(r2$ok)
  expect_identical(r2$value$sections[[1]]$body, "b")
  r3 <- diann.gui:::agent_extract_json("not json")
  expect_false(r3$ok)
})
