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
