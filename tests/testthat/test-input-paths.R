# v1.18 输入方式: 手动输入路径解析 / .d 判定 / 表格列名本地化
# 覆盖: 选择文件 / 扫描目录 / 手动输入三种模式下 --f 与 --dir-all 的落点,
#       布鲁克 .d 目录 (目录型输入) 不被当成文件选择器的产物,
#       监控页中文表头在英文界面下被翻译。

parse_input_paths <- diann.gui:::parse_input_paths
input_kinds <- diann.gui:::input_kinds
localize_col_names <- diann.gui:::localize_col_names

test_that("parse_input_paths: 每行一个, 支持分号/引号/空白/去重", {
  expect_equal(parse_input_paths(NULL), character(0))
  expect_equal(parse_input_paths(""), character(0))
  expect_equal(parse_input_paths("   \n\n  "), character(0))
  txt <- paste0("  /d/a.raw \n",
                "/d/20221016_sample.d\n",
                "\"/d/b.d/\"\n",
                "'/d/c.raw' ; /d/d.mzML\n",
                "/d/a.raw\n")      # 重复项应去掉
  expect_equal(parse_input_paths(txt),
               c("/d/a.raw", "/d/20221016_sample.d", "/d/b.d", "/d/c.raw", "/d/d.mzML"))
  # 路径中的空格不拆 (布鲁克 .d 的父目录常含空格)
  expect_equal(parse_input_paths("/data/my run/x.d"), "/data/my run/x.d")
  # 根目录去掉尾斜杠后不能变成空串
  expect_equal(parse_input_paths("/"), "/")
})

test_that("input_kinds: .d 目录 / .raw / 其它分别判定", {
  expect_equal(input_kinds(c("/d/a.d", "/d/b.d/", "/d/c.raw", "/d/e.mzML", "/d/f.dia")),
               c("d", "d", "raw", "other", "other"))
  expect_equal(input_kinds(character(0)), character(0))
})

test_that("手动输入模式: .d 目录与 .raw 都落到 --f (不走 --dir-all)", {
  p <- base_params(list(raw_mode = "manual",
                        raws = c("/d/run1.raw", "/d/20221016_sample.d"),
                        raw_dir = "", fastas = "/d/db.fasta", lib = "/d/in.speclib"))
  cmd <- paste(build_diann_chunks(p), collapse = " ")
  expect_match(cmd, "--f '/d/run1.raw' --f '/d/20221016_sample.d'", fixed = TRUE)
  expect_false(grepl("--dir-all", cmd, fixed = TRUE))
  # 转换模式同样用 --f 提交 .d 目录
  p2 <- base_params(list(raw_mode = "manual", convert_only = TRUE,
                         raws = "/d/20221016_sample.d"))
  cmd2 <- paste(build_diann_chunks(p2), collapse = " ")
  expect_match(cmd2, "--f '/d/20221016_sample.d'", fixed = TRUE)
  expect_match(cmd2, "--convert", fixed = TRUE)
})

test_that("目录模式仍走 --dir-all (手动输入不改变既有语义)", {
  p <- base_params(list(raw_mode = "dir", raw_dir = "/d/raws", raws = character(0)))
  cmd <- paste(build_diann_chunks(p), collapse = " ")
  expect_match(cmd, "--dir-all '/d/raws'", fixed = TRUE)
  expect_false(grepl("--f ", cmd, fixed = TRUE))
})

with_lang <- function(lang, code) {
  old <- Sys.getenv("DIANN_GUI_LANG", unset = "")
  Sys.setenv(DIANN_GUI_LANG = lang)
  on.exit({
    if (nzchar(old)) Sys.setenv(DIANN_GUI_LANG = old) else Sys.unsetenv("DIANN_GUI_LANG")
    diann.gui:::i18n_reset()
  }, add = TRUE)
  diann.gui:::i18n_reset()
  force(code)
}

test_that("localize_col_names: 英文界面翻译表头, 中文界面原样", {
  d <- data.frame(节点 = "node1", `CPU(分配/空闲/总)` = "1/2/4", 状态 = "idle",
                  stringsAsFactors = FALSE, check.names = FALSE)
  zh <- with_lang("zh", localize_col_names(d))
  expect_equal(names(zh), names(d))
  en <- with_lang("en", localize_col_names(d))
  expect_equal(names(en), c("Node", "CPU (alloc/idle/total)", "State"))
  # 数据不变, 只改列名; 非数据框/空表安全返回
  expect_equal(en$Node, d$节点)
  expect_null(localize_col_names(NULL))
  expect_equal(ncol(localize_col_names(data.frame())), 0L)
})
