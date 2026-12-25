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

# ---- v1.20 下游报告解读: interpretation schema ----

test_that("agent_interpret_finalize: sections 归一化、severity 钳制、规则合并", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  cfg$model <- "m"
  snap <- list(kind = "report", report = list(generated_at = "2026-12-05T00:00:00Z"))
  checks <- data.frame(rule_id = "D01", severity = "warning", field = "proteins_final",
                       evidence = "proteins_final=800", message = "few",
                       stringsAsFactors = FALSE)
  body <- '{"summary":"ok","sections":[{"title":"A","body":"b"},{"title":"","body":""},{"title":"B","body":"c"}],"next_steps":["s1"],"findings":[{"severity":"blocker","field":"x","message":"m"}],"confidence":"high"}'
  r <- diann.gui:::agent_interpret_finalize(cfg, snap, checks,
        list(ok = TRUE, content = body, usage = NULL, elapsed_ms = 2), "q", "zh", 100L)
  expect_true(r$ok)
  iv <- r$interpretation
  expect_identical(iv$schema, "diann.gui/interpretation/1")
  expect_named(iv, c("schema", "review_id", "kind", "created_at", "model",
                     "base_url_host", "temperature", "prompt_version", "rules_version",
                     "digest_generated_at", "question", "summary", "sections",
                     "next_steps", "findings", "confidence", "needs_human_review",
                     "repaired", "usage", "elapsed_ms", "chars_sent"))
  expect_length(iv$sections, 2L)
  expect_identical(iv$sections[[2]]$title, "B")
  expect_identical(iv$rules_version, "D01-D06/1")
  expect_identical(iv$chars_sent, 100L)
  mod <- iv$findings[[length(iv$findings)]]
  expect_identical(mod$severity, "info")
  expect_true(any(vapply(iv$findings, function(f) f$rule_id == "D01" && f$source == "rule",
                         logical(1))))
  expect_identical(iv$next_steps[[1]], "s1")
})

test_that("agent_interpret_finalize: 缺 summary / 非法 JSON 报错", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  snap <- list(kind = "report", report = list())
  r <- diann.gui:::agent_interpret_finalize(cfg, snap, NULL,
        list(ok = TRUE, content = '{"sections":[]}', usage = NULL, elapsed_ms = 1))
  expect_false(r$ok)
  expect_identical(r$error, "schema")
  r2 <- diann.gui:::agent_interpret_finalize(cfg, snap, NULL,
        list(ok = TRUE, content = "not json", usage = NULL, elapsed_ms = 1))
  expect_false(r2$ok)
  expect_identical(r2$error, "invalid_json")
  r3 <- diann.gui:::agent_interpret_finalize(cfg, snap, NULL,
        list(ok = FALSE, error = "http_500", message = "fail"))
  expect_false(r3$ok)
  expect_identical(r3$error, "http_500")
})

test_that("解读结果按 review_id 归档并可列出", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  snap <- list(kind = "report", report = list(generated_at = "2026-12-05T00:00:00Z"))
  body <- '{"summary":"ok","sections":[{"title":"A","body":"b"}],"next_steps":[],"findings":[],"confidence":"high"}'
  r <- diann.gui:::agent_interpret_finalize(cfg, snap, NULL,
        list(ok = TRUE, content = body, usage = NULL, elapsed_ms = 1))
  d <- tempfile(); dir.create(d)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  f <- diann.gui:::agent_review_save(r$interpretation, d)
  expect_true(file.exists(f))
  expect_identical(basename(f), paste0(r$interpretation$review_id, ".json"))
  js <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  expect_identical(js$schema, "diann.gui/interpretation/1")
  expect_true(length(diann.gui:::agent_review_list(d)) >= 1L)
})
