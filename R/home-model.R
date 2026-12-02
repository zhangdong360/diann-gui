# ============================================================
# home-model.R — 首页 / 「项目环境参数」页的数据模型 (v1.17)
#
# 纯函数, 不依赖 shiny::session, 便于单测:
#   NAV_TARGETS        导航目标表 (data-nav key -> 页签 + 页内锚点)
#   home_env_state()   四张环境卡的只读状态 (ready / total / cards)
#   home_doc_url()     仓库内文档链接 (中文文件名走 URLencode)
#   home_pill()        状态词与样式类 (可用 / 需处理 / 未配置)
#
# 契约: NAV_TARGETS 的 tab 必须真实存在于 ui.R 的 tabItem;
#       anchor 必须是 ui.R 中已声明的 box id (tests/testthat/test-home.R 守护)。
# ============================================================

NAV_TARGETS <- list(
  home          = list(tab = "home",       anchor = NULL),
  env           = list(tab = "env",        anchor = NULL),
  env_apptainer = list(tab = "env",        anchor = "box-apptainer"),
  env_sif       = list(tab = "env",        anchor = "box-sif"),
  analysis      = list(tab = "analysis",   anchor = NULL),
  monitor       = list(tab = "monitor",    anchor = NULL),
  downstream    = list(tab = "downstream", anchor = NULL),
  assistant     = list(tab = "assistant",  anchor = NULL),
  help          = list(tab = "help",       anchor = NULL),
  changelog     = list(tab = "changelog",  anchor = NULL)
)

home_repo_url <- function() GUI_REPO_URL

# 仓库内 docs/ 的绝对链接: 中文文件名必须 URLencode, 否则部分浏览器/代理会截断
home_doc_url <- function(file) {
  paste0(GUI_REPO_URL, "/blob/main/docs/", utils::URLencode(file, reserved = TRUE))
}

# 状态词: 不只靠颜色 (ok/warn/muted 各有文字)
home_pill <- function(status) {
  if (!status %in% c("ok", "warn", "muted")) status <- "muted"
  list(status = status,
       cls = paste0("home-pill-", status),
       label = switch(status,
                      ok = tr_("可用"),
                      warn = tr_("需处理"),
                      muted = tr_("未配置")))
}

# 从 base_url 取主机名 (仅展示用; 不解析路径)
home_url_host <- function(url) {
  x <- sub("^[a-zA-Z]+://", "", trimws(as.character(url)[1] %||% ""))
  sub("/.*$", "", x)
}

# 单值安全取字符 (NA/NULL/长度0 -> "")
home_chr1 <- function(x) {
  if (is.null(x) || !length(x)) return("")
  v <- as.character(x[1])
  if (is.na(v)) "" else v
}

# 四张环境卡的只读状态。所有输入都由既有 reactive / 纯函数提供, 本函数不探测、不跑容器。
home_env_state <- function(backend = "slurm", backend_auto = TRUE,
                           apptainer_df = NULL, apptainer_sel = "",
                           sif_df = NULL, agent_cfg = NULL) {
  backend <- if (identical(home_chr1(backend), "local")) "local" else "slurm"
  cards <- list()

  # ---- 1) 执行后端 (启动时已解析, 恒为可用) ----
  be <- home_pill("ok")
  cards[[length(cards) + 1L]] <- list(
    key = "backend", icon = "server", title = tr_("执行后端"),
    status = be$status, status_label = be$label, pill_cls = be$cls,
    detail = sprintf("%s · %s", backend_label(backend),
                     if (isTRUE(backend_auto)) tr_("自动检测") else tr_("配置指定")),
    nav = "env", action = tr_("去查看"))

  # ---- 2) apptainer 运行时 ----
  ap_sel <- trimws(home_chr1(apptainer_sel))
  n_cands <- if (is.null(apptainer_df)) 0L else nrow(apptainer_df)
  ap_ok <- FALSE; ap_ver <- ""
  if (n_cands > 0) {
    hit <- apptainer_df[as.character(apptainer_df$path) == ap_sel, , drop = FALSE]
    if (nrow(hit) && isTRUE(hit$ok[1])) {
      ap_ok <- TRUE
      ap_ver <- home_chr1(hit$version)
    }
  }
  if (!ap_ok && nzchar(ap_sel) && file.exists(ap_sel) && file.access(ap_sel, 1) == 0) ap_ok <- TRUE
  if (ap_ok) {
    st <- home_pill("ok")
    det <- if (nzchar(ap_ver)) sprintf("v%s · %s", ap_ver, ap_sel) else ap_sel
  } else if (n_cands > 0) {
    st <- home_pill("warn")
    det <- tr_("识别到 %d 个候选, 版本未确认", n_cands)
  } else {
    st <- home_pill("warn")
    det <- tr_("未识别到 apptainer, 可在本页手动指定路径")
  }
  cards[[length(cards) + 1L]] <- list(
    key = "apptainer", icon = "cube", title = tr_("apptainer 运行时"),
    status = st$status, status_label = st$label, pill_cls = st$cls,
    detail = det, nav = "env_apptainer", action = tr_("去验证"))

  # ---- 3) DIA-NN 镜像 (.sif) ----
  n_sif <- if (is.null(sif_df)) 0L else nrow(sif_df)
  ver_flags <- if (n_sif > 0) as.logical(sif_df$verified) else logical(0)
  n_ver <- if (length(ver_flags)) sum(ver_flags %in% TRUE) else 0L
  top_ver <- ""
  if (n_ver > 0) {
    idx <- which(ver_flags %in% TRUE)[1]
    top_ver <- home_chr1(sif_df$ver[idx])
  }
  if (n_sif == 0) {
    st <- home_pill("warn"); det <- tr_("未扫描到 .sif 镜像, 请检查 config.R 的 SIF_DIRS")
  } else if (n_ver == 0) {
    st <- home_pill("warn"); det <- tr_("共 %d 个镜像, 版本未识别", n_sif)
  } else {
    st <- home_pill("ok"); det <- tr_("共 %d 个镜像 · 已识别 %d 个 · 最高 v%s", n_sif, n_ver, top_ver)
  }
  cards[[length(cards) + 1L]] <- list(
    key = "sif", icon = "compact-disc", title = tr_("DIA-NN 镜像 (.sif)"),
    status = st$status, status_label = st$label, pill_cls = st$cls,
    detail = det, nav = "env_sif", action = tr_("去导入"))

  # ---- 4) AI 模型 ----
  base <- trimws(home_chr1(agent_cfg$base_url %||% ""))
  if (nzchar(base)) {
    st <- home_pill("ok")
    det <- sprintf(tr_("模型 %s @ %s"), home_chr1(agent_cfg$model %||% "?"), home_url_host(base))
  } else {
    st <- home_pill("muted")
    det <- tr_("未配置模型, 可在「AI 助手」页设置")
  }
  cards[[length(cards) + 1L]] <- list(
    key = "agent", icon = "robot", title = tr_("AI 模型"),
    status = st$status, status_label = st$label, pill_cls = st$cls,
    detail = det, nav = "assistant", action = tr_("去配置"))

  ready <- sum(vapply(cards, function(cd) identical(cd$status, "ok"), logical(1)))
  list(total = as.integer(length(cards)), ready = as.integer(ready), cards = cards)
}
