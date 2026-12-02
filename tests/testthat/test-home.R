# v1.17 首页 /「项目环境参数」页契约测试
# 覆盖: 页签存在与顺序、首页零输入控件、环境卡状态四象限、导航目标表、
#       文档链接编码、analysis_only 不渲染首页、英文渲染。

ui_html <- function(analysis_only = FALSE, lang = "zh") {
  old <- Sys.getenv("DIANN_GUI_LANG", unset = "")
  Sys.setenv(DIANN_GUI_LANG = lang)
  on.exit({
    if (nzchar(old)) Sys.setenv(DIANN_GUI_LANG = old) else Sys.unsetenv("DIANN_GUI_LANG")
    diann.gui:::i18n_reset()
  }, add = TRUE)
  diann.gui:::i18n_reset()
  as.character(diann.gui:::app_ui(analysis_only))
}

html_between <- function(html, from, to) {
  # 必须用 id= 定位 tab-pane: 侧边栏同时有 href="#shiny-tab-*" 链接, 用裸名字会切错
  i1 <- regexpr(paste0('id="', from, '"'), html, fixed = TRUE)
  i2 <- regexpr(paste0('id="', to, '"'), html, fixed = TRUE)
  if (i1 < 0 || i2 < 0 || i2 <= i1) return("")
  substr(html, i1, i2)
}

test_that("首页与环境页存在, 顺序为 首页 -> 环境 -> 提交分析", {
  h <- ui_html()
  i_home <- regexpr("shiny-tab-home", h, fixed = TRUE)
  i_env <- regexpr("shiny-tab-env", h, fixed = TRUE)
  i_ana <- regexpr("shiny-tab-analysis", h, fixed = TRUE)
  expect_true(i_home > 0 && i_env > i_home && i_ana > i_env)
  expect_true(grepl('data-value="home"', h, fixed = TRUE))
  expect_true(grepl('data-value="env"', h, fixed = TRUE))
})

test_that("首页不含任何 Shiny 输入控件 (只读导航页)", {
  sl <- html_between(ui_html(), "shiny-tab-home", "shiny-tab-env")
  expect_true(nzchar(sl))
  for (bad in c("shiny-input-container", "action-button", "<select", "<input",
                "file-input", "shiny-file-input", "shinyDirButton")) {
    expect_false(grepl(bad, sl, fixed = TRUE), info = bad)
  }
})

test_that("首页静态结构: 环境卡输出位 / 4 步流程 / 帮助链接 / GitHub 图标", {
  sl <- html_between(ui_html(), "shiny-tab-home", "shiny-tab-env")
  expect_true(nzchar(sl))
  # 环境卡由服务端渲染 (实时状态), 首页静态 HTML 里只应有输出占位符
  expect_true(grepl('id="home_env_cards"', sl, fixed = TRUE))
  expect_equal(lengths(regmatches(sl, gregexpr('class="home-step"', sl))), 4L)
  expect_true(grepl("新手指南", sl, fixed = TRUE))
  expect_true(grepl("技术手册", sl, fixed = TRUE))
  expect_true(grepl("github.com/zhangdong360/diann-gui", sl, fixed = TRUE))
  expect_true(grepl('rel="noopener noreferrer"', sl, fixed = TRUE))
  expect_true(grepl('target="_blank"', sl, fixed = TRUE))
})

test_that("NAV_TARGETS 的页签与锚点在 ui 中真实存在", {
  nt <- diann.gui:::NAV_TARGETS
  expect_length(nt, 10)
  h <- ui_html()
  tabs <- unique(regmatches(h, gregexpr('data-value="[a-z]+"', h))[[1]])
  tabs <- sub('^data-value="', "", sub('"$', "", tabs))
  for (k in names(nt)) {
    expect_true(nt[[k]]$tab %in% tabs, info = paste("tab", k, nt[[k]]$tab))
    if (!is.null(nt[[k]]$anchor)) {
      expect_true(grepl(paste0('id="', nt[[k]]$anchor, '"'), h, fixed = TRUE),
                  info = paste("anchor", k, nt[[k]]$anchor))
    }
  }
})

fake_sif <- function(n = 3L, verified = 2L) {
  n <- as.integer(n); verified <- as.integer(verified)
  # 零行分支必须手写: paste0("/d/i", integer(0), ".sif") 会把零长度参数当 "" 而返回长度 1
  if (n <= 0L) {
    return(data.frame(path = character(0), name = character(0),
                      size = numeric(0), mtime = numeric(0), ver = character(0),
                      verified = logical(0), probe_message = character(0),
                      stringsAsFactors = FALSE))
  }
  data.frame(path = paste0("/d/i", seq_len(n), ".sif"),
             name = paste0("i", seq_len(n), ".sif"),
             size = rep(1, n), mtime = rep(1, n),
             ver = c(rep("2.7.0", verified), rep(NA, n - verified)),
             verified = c(rep(TRUE, verified), rep(FALSE, n - verified)),
             probe_message = rep("", n), stringsAsFactors = FALSE)
}

test_that("home_env_cards_ui 渲染 4 张带 data-nav 的卡片", {
  st <- diann.gui:::home_env_state(
    backend = "slurm", backend_auto = TRUE,
    apptainer_df = data.frame(path = "/usr/bin/apptainer", kind = "apptainer",
                              source = "PATH", version = "1.4.5", ok = TRUE,
                              stringsAsFactors = FALSE),
    apptainer_sel = "/usr/bin/apptainer",
    sif_df = fake_sif(3L, 2L),
    agent_cfg = list(base_url = "http://127.0.0.1:18080/v1", model = "m"))
  html <- as.character(diann.gui:::home_env_cards_ui(st))
  expect_equal(lengths(regmatches(html, gregexpr('class="home-card"', html))), 4L)
  for (key in c("env", "env_apptainer", "env_sif", "assistant")) {
    expect_true(grepl(paste0('data-nav="', key, '"'), html, fixed = TRUE), info = key)
  }
  expect_equal(lengths(regmatches(html, gregexpr('class="home-pill', html))), 4L)
})

test_that("home_env_state: 全就绪 = 4/4", {
  st <- diann.gui:::home_env_state(
    backend = "slurm", backend_auto = TRUE,
    apptainer_df = data.frame(path = "/usr/bin/apptainer", kind = "apptainer",
                              source = "PATH", version = "1.4.5", ok = TRUE,
                              stringsAsFactors = FALSE),
    apptainer_sel = "/usr/bin/apptainer",
    sif_df = fake_sif(3L, 2L),
    agent_cfg = list(base_url = "http://127.0.0.1:18080/v1", model = "gpt-local"))
  expect_equal(st$ready, 4L)
  expect_equal(st$total, 4L)
  expect_equal(vapply(st$cards, function(x) x$status, ""), rep("ok", 4L))
})

test_that("home_env_state: 无 apptainer / 镜像未识别 / AI 未配置 -> 1/4", {
  st <- diann.gui:::home_env_state(
    backend = "local", backend_auto = FALSE,
    apptainer_df = NULL, apptainer_sel = "",
    sif_df = fake_sif(3L, 0L),
    agent_cfg = list(base_url = "", model = ""))
  expect_equal(st$ready, 1L)
  expect_equal(vapply(st$cards, function(x) x$status, ""), c("ok", "warn", "warn", "muted"))
  expect_true(grepl("本地单机", st$cards[[1]]$detail, fixed = TRUE))
  expect_true(grepl("配置指定", st$cards[[1]]$detail, fixed = TRUE))
})

test_that("home_env_state: 无镜像与有镜像未识别都算需处理", {
  st0 <- diann.gui:::home_env_state(backend = "slurm", sif_df = fake_sif(0L, 0L))
  expect_equal(st0$cards[[3]]$status, "warn")
  expect_true(grepl("SIF_DIRS", st0$cards[[3]]$detail, fixed = TRUE))
  st1 <- diann.gui:::home_env_state(backend = "slurm", sif_df = fake_sif(2L, 1L))
  expect_equal(st1$cards[[3]]$status, "ok")
  expect_true(grepl("已识别 1 个", st1$cards[[3]]$detail, fixed = TRUE))
})

test_that("home_doc_url 对中文文件名 URLencode, 且指向仓库 docs/", {
  u <- diann.gui:::home_doc_url("DIANN_GUI_技术手册.md")
  expect_true(startsWith(u, "https://github.com/zhangdong360/diann-gui/blob/main/docs/"))
  expect_true(grepl("%E6%8A%80", u, fixed = TRUE))
  expect_false(grepl("技术手册", u, fixed = TRUE))
})

test_that("GUI_REPO_URL 与 DESCRIPTION 的 URL 一致 (防漂移)", {
  d <- read.dcf(system.file("DESCRIPTION", package = "diann.gui"))
  expect_equal(diann.gui:::GUI_REPO_URL, unname(d[1, "URL"]))
})

test_that("analysis_only 模式不渲染首页与环境页", {
  h <- ui_html(analysis_only = TRUE)
  expect_false(grepl("shiny-tab-home", h, fixed = TRUE))
  expect_false(grepl("shiny-tab-env", h, fixed = TRUE))
  expect_true(grepl("shiny-tab-downstream", h, fixed = TRUE))
})

test_that("英文模式下首页渲染英文文案", {
  sl <- html_between(ui_html(lang = "en"), "shiny-tab-home", "shiny-tab-env")
  expect_true(grepl("Environment and settings", sl, fixed = TRUE))
  expect_true(grepl("Start a submission", sl, fixed = TRUE))
  expect_false(grepl("环境与设置", sl, fixed = TRUE))
})
