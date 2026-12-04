# v1.19 设计系统契约: 令牌存在、组件样式存在、受保护选择器不变、服务端无内联色值
theme_css <- function() as.character(diann.gui:::THEME_CSS_TAG)

test_that("设计令牌与组件样式存在", {
  css <- theme_css()
  for (token in c("--c-brand:#1F6FB2", "--c-brand-deep:#123A5A", "--c-ok:#2E7D57",
                  "--c-line:#E3E9F1", "--r-card:8px", "--sh-1:")) {
    expect_true(grepl(token, css, fixed = TRUE), info = token)
  }
  for (cls in c(".app-banner", ".status-pill", ".step-chip", ".code-panel",
                "#raw_mode", ".nav-tabs", ".model-chip", ".review-card")) {
    expect_true(grepl(cls, css, fixed = TRUE), info = cls)
  }
})

test_that("UI helpers 可用", {
  expect_true(is.function(diann.gui:::app_banner))
  expect_true(is.function(diann.gui:::status_pill))
  expect_true(is.function(diann.gui:::step_chip))
  h <- as.character(diann.gui:::status_pill("Ready", "ok"))
  expect_true(grepl("status-pill is-ok", h, fixed = TRUE))
})

test_that("app_ui 保留受保护选择器与分组导航", {
  h <- as.character(diann.gui:::app_ui())
  for (s in c("home_env_cards", 'class="home-step"', 'class="gh-link"',
              "lang-seg", 'data-value="home"', "shiny-tab-analysis",
              "app-banner", "box-files", "import_cmd")) {
    expect_true(grepl(s, h, fixed = TRUE), info = s)
  }
  expect_true(grepl(diann.gui:::tr_("工作台"), h, fixed = TRUE))
  expect_true(grepl(diann.gui:::tr_("配置与帮助"), h, fixed = TRUE))
})

test_that("服务端不再写内联色值", {
  skip_if(!nzchar(PROJECT_ROOT), "安装态无源码树")
  src <- readLines(file.path(PROJECT_ROOT, "R", "server.R"), warn = FALSE)
  expect_false(any(grepl("#[0-9a-fA-F]{6}", src)))
})
