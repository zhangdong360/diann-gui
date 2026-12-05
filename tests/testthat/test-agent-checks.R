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

# ---- v1.20 下游报告解读: D01-D06 确定性观察规则 ----

test_that("agent_checks_downstream: D01/D02/D03/D06 触发且 severity 正确", {
  dg <- list(prep = list(n_final = 800, miss_pct = 30, n_groups = 2,
                         group_n = list(KO = 2L, Ctrl = 6L)),
             de = list(mode = "single", union_sig = 10, pairs = list()),
             enrich = NULL, modules = c("qc", "de"),
             params_echo = list(de_logFC_cutoff = 1, de_pval_cutoff = 0.05))
  ch <- diann.gui:::agent_checks_downstream(dg, lang = "zh")
  expect_setequal(ch$rule_id, c("D01", "D02", "D03", "D06"))
  expect_true(all(ch$severity %in% c("warning", "info")))
  expect_identical(ch$severity[ch$rule_id == "D01"], "warning")
  expect_identical(ch$severity[ch$rule_id == "D03"], "warning")
  expect_identical(ch$severity[ch$rule_id == "D06"], "warning")
  expect_identical(ch$severity[ch$rule_id == "D02"], "info")
})

test_that("agent_checks_downstream: D04/D05 与字段缺失跳过", {
  dg0 <- list(prep = list(n_final = 1000), de = list(union_sig = 0, pairs = list()),
              params_echo = list(de_logFC_cutoff = 1, de_pval_cutoff = 0.05))
  ch0 <- diann.gui:::agent_checks_downstream(dg0, "zh")
  expect_true("D04" %in% ch0$rule_id)
  dg1 <- list(prep = list(n_final = 1000), de = list(union_sig = 500),
              params_echo = list())
  ch1 <- diann.gui:::agent_checks_downstream(dg1, "zh")
  expect_true("D05" %in% ch1$rule_id)
  expect_identical(ch1$severity[ch1$rule_id == "D05"], "warning")
  # 空 digest: 只有 D02 (模块缺失) 这类事实性提示, 不触发数值规则
  ch_empty <- diann.gui:::agent_checks_downstream(list(), "zh")
  expect_false(any(c("D01", "D03", "D04", "D05", "D06") %in% ch_empty$rule_id))
  expect_true(all(ch_empty$rule_id == "D02" & ch_empty$severity == "info"))
})

test_that("agent_checks_downstream: 英文消息与规则版本", {
  dg <- list(prep = list(n_final = 800, group_n = list(A = 2L)))
  ch <- diann.gui:::agent_checks_downstream(dg, lang = "en")
  expect_true(any(grepl("Few proteins retained", ch$message)))
  expect_identical(diann.gui:::agent_downstream_rules_version(), "D01-D06/1")
  expect_setequal(diann.gui:::AGENT_DOWNSTREAM_RULE_IDS,
                  c("D01", "D02", "D03", "D04", "D05", "D06"))
})
