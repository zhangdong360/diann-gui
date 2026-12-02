# agent-review: schema 校验、规则合并、原子落盘

test_that("finalize 合并规则与模型 findings 并保留规则 severity", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  cfg$model <- "m"
  snap <- list(kind = "draft", job = NULL)
  checks <- data.frame(rule_id = "R03", severity = "blocker", field = "lib",
                       evidence = "lib=", message = "no lib", stringsAsFactors = FALSE)
  body <- '{"summary":"有问题","findings":[{"rule_id":"MODEL","severity":"weird","field":"x","evidence":"y","message":"z"}],"confidence":"high"}'
  chat <- list(ok = TRUE, content = body, usage = list(total_tokens = 10), elapsed_ms = 100)
  r <- diann.gui:::agent_review_finalize(cfg, snap, checks, chat)
  expect_true(r$ok)
  expect_equal(length(r$review$findings), 2)
  expect_equal(r$review$findings[[1]]$severity, "blocker")
  expect_equal(r$review$findings[[1]]$source, "rule")
  expect_equal(r$review$findings[[2]]$severity, "info")
  expect_equal(r$review$base_url_host, "127.0.0.1:1")
})

test_that("规则与模型重复的 findings 合并为一条", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  checks <- data.frame(rule_id = "R03", severity = "blocker", field = "lib",
                       evidence = "lib=", message = "no lib", stringsAsFactors = FALSE)
  body <- '{"summary":"x","findings":[{"rule_id":"R03","severity":"warning","field":"lib","evidence":"lib=","message":"补充说明"}],"confidence":"high"}'
  r <- diann.gui:::agent_review_finalize(cfg, list(kind = "draft"), checks,
        list(ok = TRUE, content = body, usage = NULL, elapsed_ms = 1))
  expect_true(r$ok)
  expect_equal(length(r$review$findings), 1)
  expect_equal(r$review$findings[[1]]$severity, "blocker")
  expect_match(r$review$findings[[1]]$message, "模型补充")
})

test_that("非法 JSON 与缺 summary 分别报错", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  snap <- list(kind = "draft", job = NULL)
  r <- diann.gui:::agent_review_finalize(cfg, snap, NULL,
        list(ok = TRUE, content = "not json", usage = NULL, elapsed_ms = 1))
  expect_false(r$ok)
  expect_equal(r$error, "invalid_json")
  r2 <- diann.gui:::agent_review_finalize(cfg, snap, NULL,
        list(ok = TRUE, content = '{"findings":[]}', usage = NULL, elapsed_ms = 1))
  expect_false(r2$ok)
  expect_equal(r2$error, "schema")
})

test_that("审阅记录原子落盘并可列出", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  d <- tempfile()
  dir.create(d)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  snap <- list(kind = "draft", job = NULL)
  body <- '{"summary":"ok","findings":[],"confidence":"high"}'
  r <- diann.gui:::agent_review_finalize(cfg, snap, NULL,
        list(ok = TRUE, content = body, usage = NULL, elapsed_ms = 1))
  f <- diann.gui:::agent_review_save(r$review, d)
  expect_true(file.exists(f))
  expect_true(grepl("ai_review", f, fixed = TRUE))
  js <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  expect_equal(js$summary, "ok")
  expect_null(js$api_key)
  lst <- diann.gui:::agent_review_list(d)
  expect_true(length(lst) >= 1)
})
