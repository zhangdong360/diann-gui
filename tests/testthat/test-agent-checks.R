# agent-checks: 规则命中与留空语义

test_that("无库且无 FASTA 触发 R03 blocker", {
  p <- base_params(list(lib = "", fastas = character(0)))
  ch <- diann.gui:::agent_checks_run(p)
  expect_true(any(ch$rule_id == "R03" & ch$severity == "blocker"))
})

test_that("FDR 超范围触发 R01; 留空只给 info", {
  p <- base_params(list(qvalue = 0.2, lib = "/d/lib.speclib"))
  ch <- diann.gui:::agent_checks_run(p)
  expect_true(any(ch$rule_id == "R01" & ch$severity == "warning"))
  p2 <- base_params(list(qvalue = NA_real_, lib = "/d/lib.speclib"))
  ch2 <- diann.gui:::agent_checks_run(p2)
  expect_true(any(ch2$rule_id == "R01" & ch2$severity == "info"))
})

test_that("gen-spec-lib 无 FASTA / out-lib 未勾选触发 R04", {
  p <- base_params(list(gen_spec_lib = TRUE, fastas = character(0), lib = "/d/lib.speclib"))
  ch <- diann.gui:::agent_checks_run(p)
  expect_true(any(ch$rule_id == "R04"))
  p2 <- base_params(list(gen_spec_lib = FALSE, out_lib = "/o/lib.speclib", lib = "/d/lib.speclib"))
  ch2 <- diann.gui:::agent_checks_run(p2)
  expect_true(any(ch2$rule_id == "R04"))
})

test_that("修饰行不完整触发 R05", {
  p <- base_params(list(lib = "/d/lib.speclib",
                        var_mod_rows = list(c("UniMod:35", "", "M"))))
  ch <- diann.gui:::agent_checks_run(p)
  expect_true(any(ch$rule_id == "R05" & ch$severity == "warning"))
})

test_that("convert_only 下设置分析参数给出 R10 info", {
  p <- base_params(list(convert_only = TRUE, qvalue = 0.01))
  ch <- diann.gui:::agent_checks_run(p)
  expect_true(any(ch$rule_id == "R10" & ch$severity == "info"))
})

test_that("规则结果按 blocker/warning/info 排序", {
  p <- base_params(list(qvalue = 0.2, lib = "", fastas = character(0)))
  ch <- diann.gui:::agent_checks_run(p)
  sev <- ch$severity
  expect_equal(sev, sev[order(match(sev, c("blocker", "warning", "info")))])
})

test_that("英文模式下规则消息为英文", {
  p <- base_params(list(lib = "", fastas = character(0)))
  ch <- diann.gui:::agent_checks_run(p, lang = "en")
  expect_true(any(ch$rule_id == "R03" & grepl("Neither", ch$message)))
})
