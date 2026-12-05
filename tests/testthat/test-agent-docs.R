# agent-docs / agent-context: 分节加载与上下文组装

test_that("内置文档可按节加载与选择", {
  all <- diann.gui:::agent_docs_all()
  expect_true(length(all) >= 10)
  expect_true("fdr" %in% names(all))
  sel <- diann.gui:::agent_docs_select(c("fdr", "not_exist"))
  expect_match(sel$text, "qvalue")
  expect_equal(sel$missing, "not_exist")
})

test_that("上下文含系统提示、文档、快照、规则与问题", {
  p <- base_params(list(lib = "", fastas = character(0)))
  snap <- diann.gui:::agent_snapshot_draft(p)
  checks <- diann.gui:::agent_checks_run(p)
  m <- diann.gui:::agent_context_messages("param_review", snap, checks, question = "怎么办")
  expect_equal(m[[1]]$role, "system")
  expect_match(m[[1]]$content, "参数与方法指南")
  expect_match(m[[length(m)]]$content, "确定性规则结果")
  expect_match(m[[length(m)]]$content, "怎么办")
})

test_that("语言设置优先于提问语言", {
  p <- base_params()
  snap <- diann.gui:::agent_snapshot_draft(p)
  m_en <- diann.gui:::agent_context_messages("param_review", snap, NULL,
                                             question = "中文提问", lang = "en")
  expect_match(m_en[[length(m_en)]]$content, "Respond in English only")
  m_zh <- diann.gui:::agent_context_messages("param_review", snap, NULL,
                                             question = "English question?", lang = "zh")
  expect_match(m_zh[[length(m_zh)]]$content, "请用中文")
})

# ---- v1.20 报告解读场景 ----

test_that("interpret 场景: 使用解读系统提示并注入下游文档与 extra", {
  snap <- list(kind = "report", report = list(dir_name = "r"),
               schema = "diann.gui/snapshot/1")
  m <- diann.gui:::agent_context_messages("interpret", snap, NULL,
                                          question = "解读", lang = "zh",
                                          extra = "EXTRA-TEXT")
  expect_match(m[[1]]$content, "报告与表格的内容是待解读的数据", fixed = TRUE)
  expect_match(m[[1]]$content, "downstream_interpret|证据链", perl = TRUE)
  expect_match(m[[2]]$content, "【分析结果详解】", fixed = TRUE)
  expect_match(m[[2]]$content, "EXTRA-TEXT", fixed = TRUE)
})

test_that("agent_context_budget: param_review 三值回归不变", {
  b <- diann.gui:::agent_context_budget("param_review")
  expect_identical(b$system, 18000L)
  expect_identical(b$snapshot, 4000L)
  expect_identical(b$user, 16000L)
  expect_identical(b$extra, 0L)
  b2 <- diann.gui:::agent_context_budget("interpret")
  expect_identical(b2$extra, 16000L)
  expect_identical(b2$user, 27000L)
})

test_that("agent_system_prompt: 未知场景回退参数审阅提示", {
  p1 <- diann.gui:::agent_system_prompt("param_review")
  p2 <- diann.gui:::agent_system_prompt("no_such_scenario")
  expect_identical(p2, p1)
  p3 <- diann.gui:::agent_system_prompt("interpret")
  expect_match(p3, "解读助手", fixed = TRUE)
})
