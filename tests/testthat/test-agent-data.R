# agent-data: 脚本解析映射、白名单、快照

test_that("build chunks -> parse -> 参数映射闭环", {
  p <- base_params(list(lib = "/d/in.speclib", fastas = "/d/db.fasta",
                        out_dir = "/o", out_file = "/o/report.tsv",
                        qvalue = 0.01, threads = 16))
  cmd <- paste(diann.gui:::build_diann_chunks(p), collapse = " ")
  q <- diann.gui:::agent_params_from_command(diann.gui:::parse_diann_command(cmd))
  expect_equal(q$qvalue, 0.01)
  expect_equal(q$threads, 16)
  expect_equal(q$lib, "/d/in.speclib")
  expect_equal(q$fastas, "/d/db.fasta")
  expect_equal(q$report_name, "report")
  expect_equal(q$out_dir, "/o")
  expect_true(isTRUE(q$reanalyse))
})

test_that("白名单快照不含邮箱、项目简介与完整路径", {
  p <- base_params(list(lib = "/secret/dir/lib.speclib"))
  p$notify_email <- "patient@example.com"
  p$project_desc <- "某患者样本"
  p$job_name <- "patient-42"
  pub <- diann.gui:::agent_params_public(p)
  expect_false("notify_email" %in% names(pub))
  expect_false("project_desc" %in% names(pub))
  expect_false("job_name" %in% names(pub))
  expect_equal(pub$lib_name, "lib.speclib")
  expect_false(grepl("/secret/dir", pub$lib_name, fixed = TRUE))
  js <- as.character(diann.gui:::agent_snapshot_json(diann.gui:::agent_snapshot_draft(p)))
  expect_false(grepl("patient@example.com", js, fixed = TRUE))
  expect_false(grepl("project_desc", js, fixed = TRUE))
})

test_that("作业快照从脚本与产物组装, 产物缺失时降级", {
  td <- tempfile()
  dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  p <- base_params(list(out_dir = td, out_file = file.path(td, "report.tsv"),
                        lib = "/d/in.speclib", fastas = "/d/db.fasta"))
  script <- file.path(td, "run.sh")
  writeLines(diann.gui:::make_local_script(p), script)
  logp <- file.path(td, "local-1.out")
  writeLines(c("DIANN_GUI_START_EPOCH 1", "done"), logp)
  reg <- data.frame(jobid = "1", 任务名 = "T", 输出目录 = td, 日志 = logp,
                    提交时间 = "2026-12-01", script_path = script,
                    out_file = file.path(td, "report.tsv"), sif = "", apptainer = "",
                    版本 = "2.0.0", backend = "local", pid = "",
                    stringsAsFactors = FALSE, check.names = FALSE)
  r <- diann.gui:::agent_snapshot_job("1", registry = reg)
  expect_true(r$ok)
  expect_equal(r$snapshot$kind, "job")
  expect_equal(r$snapshot$diann$params$qvalue, 0.01)
  expect_true("no_downstream" %in% r$snapshot$unavailable)
  expect_null(r$snapshot$results)
})

test_that("作业不存在时给出明确错误", {
  reg <- data.frame(jobid = "1", stringsAsFactors = FALSE)
  r <- diann.gui:::agent_snapshot_job("999", registry = reg)
  expect_false(r$ok)
  expect_equal(r$error, "job_not_found")
})
