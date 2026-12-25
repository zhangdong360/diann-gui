# v1.20.1 回归: 后端配置/进程边界、下游分析输入尺度与污染物、AI 上下文与修补标记
# 每个包内部函数都经 nsget() 取 (helper.R 只别名了少数几个), 避免"函数找不到"的假失败。

nsget <- function(n) get(n, envir = asNamespace("diann.gui"))

# ---------- 后端: 非法 EXEC_BACKEND 必须 fail-closed ----------

test_that("backend_info: 非法 EXEC_BACKEND 保留 error, 启动检查会 stop", {
  old <- Sys.getenv("DIANN_GUI_EXEC_BACKEND", unset = NA)
  on.exit({
    if (is.na(old)) Sys.unsetenv("DIANN_GUI_EXEC_BACKEND")
    else Sys.setenv(DIANN_GUI_EXEC_BACKEND = old)
    try(nsget("backend_info")(refresh = TRUE), silent = TRUE)   # 还原缓存, 不污染后续用例
  }, add = TRUE)
  Sys.setenv(DIANN_GUI_EXEC_BACKEND = "cloud")
  info <- nsget("backend_info")(refresh = TRUE)
  expect_true(length(info$error) >= 1)
  expect_true(isTRUE(info$invalid_request))
  expect_error(nsget("backend_startup_check")(), "EXEC_BACKEND")
})

# ---------- 脚本路径: 同秒同名不再共用 ----------

test_that("make_job_script_path: 同一秒两次提交得到不同路径", {
  d <- tempfile("scripts"); dir.create(d)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  now <- as.POSIXct("2026-12-06 01:02:03")
  ts <- format(now, "%Y%m%d_%H%M%S")
  mk <- nsget("make_job_script_path")
  p1 <- mk(d, "demo", now = now)
  p2 <- mk(d, "demo", now = now)
  expect_false(identical(p1, p2))
  expect_identical(dirname(p1), d)
  expect_true(grepl(paste0("^diann_", ts, "_demo_"), basename(p1)))
  expect_true(grepl("\\.sh$", p1))
})

# ---------- 本地状态: 137 是强制终止, 不是超时 ----------

test_that("local_job_state: 124=超时, 137=失败, .killed 标记保留失败态", {
  d <- tempfile("lj"); dir.create(d)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  script <- file.path(d, "j.sh"); writeLines("#!/bin/bash", script)
  rc <- file.path(d, "j.rc")
  rec <- list(jobid = 1L, script_path = script, rc_path = rc, pid = 2147483647L,
              submitted_epoch = as.numeric(Sys.time()) - 600)
  st <- nsget("local_job_state")
  writeLines("124", rc)
  expect_identical(st(rec), "TIMEOUT")
  writeLines("137", rc)
  expect_identical(st(rec), "FAILED")
  invisible(file.create(paste0(script, ".killed")))
  expect_identical(st(rec), "FAILED")
})

# ---------- 预处理: CON__ 污染物 ----------

test_that("预处理: CON__ 前缀的 cRAP 蛋白被过滤", {
  df <- make_fixture_pg_matrix(seed = 11)
  df$Protein.Group[1] <- "CON__P02768"
  df$First.Protein.Description[1] <- "Serum albumin"
  p <- nsget("prep_run")(df, params = list(min_detect_frac = 0, log_transform = "raw"))
  expect_false("CON__P02768" %in% p$annot$Protein.Group)
})

# ---------- 预处理: log2 尺度 ----------

test_that("预处理: 已是 log2 尺度的矩阵不被二次取对数", {
  df <- make_fixture_pg_matrix(seed = 12)
  sc <- setdiff(colnames(df), c("Protein.Group", "Protein.Names", "PG.Genes",
                                "First.Protein.Description", "N.Sequences",
                                "N.Proteotypic.Sequences"))
  pr <- nsget("prep_run")
  lin <- pr(df, params = list(min_detect_frac = 0, log_transform = "auto"))
  expect_false(any(grepl("已跳过 log2 变换", lin$warnings)))
  df2 <- df
  df2[sc] <- log2(as.matrix(df[sc]))
  lg <- pr(df2, params = list(min_detect_frac = 0, log_transform = "auto"))
  expect_true(any(grepl("已跳过 log2 变换", lg$warnings)))
})

test_that("infer_already_logged: 线性强度判否, log2 尺度判是", {
  f <- nsget("infer_already_logged")
  expect_false(f(matrix(c(1e5, 2e6, NA), nrow = 1)))
  expect_true(f(matrix(c(18.2, 21.5, 19.9), nrow = 1)))
})

# ---------- AI: 追问上下文 ----------

test_that("agent_history_from_log: 取最近轮次, 按预算裁剪", {
  log <- list(
    list(role = "user", text = "第一问"),
    list(role = "assistant", interpret = list(summary = "第一答")),
    list(role = "user", text = paste(rep("x", 50), collapse = "")),
    list(role = "assistant", review = list(summary = "第二答"))
  )
  f <- nsget("agent_history_from_log")
  h <- f(log, max_turns = 6L, budget = 10000L)
  expect_length(h, 4)
  expect_identical(h[[1]]$role, "user")
  expect_identical(h[[2]]$role, "assistant")
  expect_match(h[[2]]$content, "第一答")
  expect_match(h[[4]]$content, "第二答")
  expect_length(f(log, max_turns = 1L, budget = 10000L), 2)
  expect_lt(length(f(log, max_turns = 6L, budget = 30L)), 4)
})

# ---------- AI: 截断修补必须留下标记 ----------

test_that("agent_extract_json: 截断输入修补后带 repaired 标记", {
  js <- nsget("agent_extract_json")("{\"summary\": \"ok\", \"messages\": [{\"text\": \"a\"}")
  expect_true(isTRUE(js$ok))
  expect_false(is.null(js$repaired))
})
