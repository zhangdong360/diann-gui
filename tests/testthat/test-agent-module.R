# v1.20 AI 助手模块: 报告模式解析状态与空状态 (不调用模型)

mod_agent_server_ns <- function() getFromNamespace("mod_agent_server", "diann.gui")
an_agent_vol <- c(Data = tempdir())

test_that("报告模式: 目录解析状态、候选下拉与空目录提示", {
  td <- tempfile(); dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  rep1 <- agent_test_make_report(td, stamp = "20261205_101010")
  rep2 <- agent_test_make_report(td, stamp = "20261206_111111")
  empty <- file.path(td, "empty"); dir.create(empty)

  shiny::testServer(mod_agent_server_ns(), args = list(
    params = function() list(), volumes = an_agent_vol), {
    session$setInputs(ctx = "report")
    msg <- paste(as.character(output$messages), collapse = "")
    expect_match(msg, "尚无结果", fixed = TRUE)
    expect_match(msg, "下游分析报告", fixed = TRUE)

    session$setInputs(report_dir = rep1)
    session$elapse(700)
    html <- paste(as.character(output$report_resolve), collapse = "")
    expect_match(html, "已定位报告", fixed = TRUE)

    session$setInputs(report_dir = td)
    session$elapse(700)
    pick <- paste(as.character(output$report_pick), collapse = "")
    expect_match(pick, "选择报告", fixed = TRUE)

    session$setInputs(report_dir = empty)
    session$elapse(700)
    html2 <- paste(as.character(output$report_resolve), collapse = "")
    expect_match(html2, "该目录下没有", fixed = TRUE)

    session$setInputs(report_dir = file.path(td, "nope"))
    session$elapse(700)
    html3 <- paste(as.character(output$report_resolve), collapse = "")
    expect_match(html3, "目录不存在或为空", fixed = TRUE)
  })
})

test_that("mod_agent_server: 注册报告目录选择与解读 token 下限", {
  b <- paste(deparse(diann.gui:::mod_agent_server), collapse = "\n")
  expect_match(b, "shinyDirChoose", fixed = TRUE)
  expect_match(b, "parseDirPath", fixed = TRUE)
  expect_match(b, "4096", fixed = TRUE)
})
