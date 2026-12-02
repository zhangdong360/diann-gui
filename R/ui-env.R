# ============================================================
# ui-env.R — 「项目环境参数」页的辅助块 (v1.17)
#
# 页面主体 (1. apptainer 运行环境 / 2. DIA-NN 版本) 由 ui.R 搬运, 这里只放:
#   env_intro_ui()      页首说明条 (静态文案)
#   env_overview_ui()   只读环境概览 (后端/配置/数据根/邮件, 纯读取)
#   env_chip_ui()       提交分析页顶部的只读环境摘要 + 跳转
# ============================================================

env_intro_ui <- function() {
  div(class = "env-intro",
    HTML(tr_(paste0(
      "这里是分析流程的第 ①② 步：选择 apptainer 运行时与 DIA-NN 镜像。",
      "两项配置按用户保存在本机（config.R 与 ~/.diann_gui 缓存），一次设好、每次提交复用；",
      "「提交分析」页从第 ③ 步开始。"))))
}

env_overview_ui <- function() {
  conf <- cfg_get("CONFIG_FILE") %||% ""
  vols <- cfg_get("BASE_VOLUMES")
  mg <- tryCatch(mail_gate_info(), error = function(e) list(enabled = FALSE))
  binfo <- tryCatch(backend_info(), error = function(e) list(auto = TRUE))
  div(class = "env-overview",
    div(class = "env-overview-item", tags$b(tr_("执行后端")),
        span(backend_label(), " (", if (isTRUE(binfo$auto)) tr_("自动检测") else tr_("配置指定"), ")")),
    div(class = "env-overview-item", tags$b(tr_("配置文件")),
        span(if (nzchar(conf)) conf else tr_("(内置默认)"))),
    div(class = "env-overview-item", tags$b(tr_("数据根")),
        span(if (length(vols)) paste(names(vols), collapse = ", ") else tr_("(未配置)"))),
    div(class = "env-overview-item", tags$b(tr_("邮件通知")),
        span(if (isTRUE(mg$enabled)) tr_("已启用") else tr_("未启用")))
  )
}

# 从 home_env_state() 里按 key 取一张卡
env_state_card <- function(state, key) {
  if (is.null(state) || !length(state$cards)) return(NULL)
  hit <- Filter(function(cd) identical(cd$key, key), state$cards)
  if (length(hit)) hit[[1]] else NULL
}

env_chip_ui <- function(state) {
  ap <- env_state_card(state, "apptainer")
  sf <- env_state_card(state, "sif")
  if (is.null(ap) || is.null(sf)) return(NULL)
  div(class = "env-chip-row",
    div(class = "env-chip",
        span(class = "env-chip-label", tr_("运行环境")),
        span(class = paste("home-pill", ap$pill_cls), ap$status_label),
        span(class = "env-chip-detail", title = ap$detail, ap$detail)),
    div(class = "env-chip",
        span(class = "env-chip-label", tr_("DIA-NN 镜像")),
        span(class = paste("home-pill", sf$pill_cls), sf$status_label),
        span(class = "env-chip-detail", title = sf$detail, sf$detail)),
    div(class = "env-chip env-chip-link", `data-nav` = "env", role = "button", tabindex = "0",
        tr_("修改环境设置 →"))
  )
}
