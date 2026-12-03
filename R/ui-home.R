# ============================================================
# ui-home.R — 「首页」页签 (v1.17)
#
# 只读导航页: 不含任何 Shiny 输入控件 (test-home.R 静态断言)。
# 可点击元素只有两类: div[role=button][data-nav] 卡片 / a[href] 外链。
# 样式与脚本走 tags$style/tags$script (包内无 www/, 不引入 resourcePath)。
# ============================================================

HOME_CSS_TAG <- tags$style(HTML(paste(c(
  ".home-wrap { max-width: 1600px; }",
  ".home-hero { background: linear-gradient(120deg, #0f2439 0%, #1d4468 55%, #2a6a99 100%); border-radius: 10px; padding: 32px 36px 30px; color: #fff; margin: 0 0 6px; box-shadow: 0 6px 18px rgba(15, 36, 57, .18); }",
  ".home-hero-brand { display: flex; align-items: center; gap: 16px; margin-bottom: 12px; }",
  ".home-mark { width: 56px; height: 56px; border-radius: 50%; background: #fff; color: #1d4468; display: flex; align-items: center; justify-content: center; font-weight: 800; font-size: 17px; letter-spacing: .5px; flex: 0 0 56px; }",
  ".home-hero h2 { font-size: 27px; font-weight: 700; margin: 0 0 3px; letter-spacing: .3px; color: #fff; }",
  ".home-tagline { color: #d7e6f2; font-size: 14px; }",
  ".home-lead { color: #eaf2f9; font-size: 15px; line-height: 1.75; max-width: 760px; margin: 0 0 16px; }",
  ".home-badges { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 18px; }",
  ".home-badge { display: inline-flex; align-items: center; gap: 7px; font-size: 12px; padding: 4px 11px; border-radius: 999px; background: rgba(255, 255, 255, .14); border: 1px solid rgba(255, 255, 255, .22); color: #f2f8fc; }",
  ".home-cta { display: flex; gap: 10px; flex-wrap: wrap; }",
  ".home-cta .btn { border-radius: 6px; padding: 8px 18px; font-weight: 600; font-size: 13.5px; }",
  ".home-btn-primary { background: #fff; color: #1d4468; border: 1px solid #fff; }",
  ".home-btn-primary:hover, .home-btn-primary:focus { background: #eaf3fb; color: #12324e; }",
  ".home-btn-ghost { background: transparent; color: #fff; border: 1px solid rgba(255, 255, 255, .55); }",
  ".home-btn-ghost:hover, .home-btn-ghost:focus { background: rgba(255, 255, 255, .12); color: #fff; }",
  ".home-section { margin: 26px 0 10px; }",
  ".home-section-title { font-size: 15px; font-weight: 700; color: #1f2d3d; display: flex; align-items: center; gap: 9px; margin: 0 0 3px; }",
  ".home-section-title::before { content: \"\"; width: 3px; height: 15px; border-radius: 2px; background: #2a6a99; display: inline-block; }",
  ".home-section-sub { color: #6b7a8a; font-size: 12px; margin: 0 0 13px 12px; }",
  ".home-cards { display: flex; flex-wrap: wrap; gap: 14px; }",
  ".home-card { flex: 1 1 240px; min-width: 220px; background: #fff; border: 1px solid #e3e8ee; border-radius: 9px; padding: 15px 17px 13px; cursor: pointer; text-align: left; display: flex; flex-direction: column; gap: 7px; transition: transform .16s ease, box-shadow .16s ease, border-color .16s ease; box-shadow: 0 1px 2px rgba(16, 36, 57, .05); }",
  ".home-card:hover { transform: translateY(-2px); box-shadow: 0 8px 20px rgba(16, 36, 57, .10); border-color: #c9d7e4; }",
  ".home-card:focus { outline: none; box-shadow: 0 0 0 3px rgba(42, 106, 153, .28), 0 8px 20px rgba(16, 36, 57, .10); }",
  ".home-card-head { display: flex; align-items: center; gap: 10px; }",
  ".home-card-icon { width: 32px; height: 32px; border-radius: 8px; display: flex; align-items: center; justify-content: center; background: #eef4f9; color: #2a6a99; font-size: 15px; flex: 0 0 32px; }",
  ".home-card-title { font-size: 14px; font-weight: 700; color: #1f2d3d; }",
  ".home-pill { display: inline-flex; align-items: center; gap: 5px; font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 999px; align-self: flex-start; }",
  ".home-pill-ok { background: #e9f7ef; color: #1f7a48; }",
  ".home-pill-warn { background: #fdf3e0; color: #96620a; }",
  ".home-pill-muted { background: #f1f4f7; color: #5f7080; }",
  ".home-dot { width: 6px; height: 6px; border-radius: 50%; background: currentColor; }",
  ".home-card-detail { font-size: 12px; color: #5f7080; line-height: 1.55; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }",
  ".home-card-link { margin-top: auto; font-size: 12px; font-weight: 700; color: #2a6a99; }",
  ".home-flow { display: flex; flex-wrap: wrap; gap: 10px; align-items: stretch; }",
  ".home-step { flex: 1 1 190px; min-width: 170px; background: #fff; border: 1px solid #e3e8ee; border-radius: 9px; padding: 13px 15px; cursor: pointer; transition: transform .16s ease, box-shadow .16s ease, border-color .16s ease; }",
  ".home-step:hover { transform: translateY(-2px); box-shadow: 0 8px 20px rgba(16, 36, 57, .10); border-color: #c9d7e4; }",
  ".home-step:focus { outline: none; box-shadow: 0 0 0 3px rgba(42, 106, 153, .28); }",
  ".home-step-num { width: 24px; height: 24px; border-radius: 50%; background: #2a6a99; color: #fff; font-size: 12px; font-weight: 700; display: flex; align-items: center; justify-content: center; margin-bottom: 8px; }",
  ".home-step-title { font-size: 13px; font-weight: 700; color: #1f2d3d; }",
  ".home-step-desc { font-size: 12px; color: #6b7a8a; margin-top: 3px; }",
  ".home-links { display: flex; flex-wrap: wrap; gap: 10px 28px; padding: 2px 0; }",
  ".home-link { display: inline-flex; align-items: center; gap: 8px; color: #2a6a99; font-size: 13px; font-weight: 600; cursor: pointer; }",
  ".home-link:hover, .home-link:focus { color: #1d4468; text-decoration: none; }",
  ".home-footer { margin-top: 26px; padding-top: 12px; border-top: 1px solid #e9eef3; color: #8a99a8; font-size: 11.5px; display: flex; flex-wrap: wrap; gap: 6px 16px; }",
  ".home-footer a { color: #6b7a8a; }",
  ".home-footer a:hover { color: #2a6a99; }",
  ".gh-link:hover, .gh-link:focus { background: rgba(0, 0, 0, .10); }",
  ".gh-mark { vertical-align: -3px; }",
  ".env-intro { background: #f5f9fc; border: 1px solid #dbe7f0; border-left: 3px solid #2a6a99; border-radius: 6px; padding: 10px 14px; color: #41525f; font-size: 13px; line-height: 1.75; margin-bottom: 12px; }",
  ".env-overview { display: grid; grid-template-columns: repeat(auto-fit, minmax(230px, 1fr)); gap: 10px 20px; }",
  ".env-overview-item { font-size: 12.5px; color: #41525f; line-height: 1.6; overflow-wrap: anywhere; }",
  ".env-overview-item b { color: #1f2d3d; font-weight: 700; margin-right: 6px; }",
  ".env-chip-row { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; margin: 0 0 10px; }",
  ".env-chip { display: inline-flex; align-items: center; gap: 8px; font-size: 12px; color: #41525f; background: #fff; border: 1px solid #e3e8ee; border-radius: 6px; padding: 5px 10px; max-width: 100%; }",
  ".env-chip-label { font-weight: 700; color: #1f2d3d; }",
  ".env-chip-detail { color: #6b7a8a; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 380px; }",
  ".env-chip-link { font-weight: 700; color: #2a6a99; cursor: pointer; }",
  ".env-chip-link:hover { background: #f2f8fc; }",
  ".box[id^=\"box-\"], .tab-pane { scroll-margin-top: 62px; }",
  "@media (max-width: 1199px) { .home-card { flex: 1 1 45%; } }",
  "@media (max-width: 991px) { .home-hero { padding: 24px 22px; } .home-hero h2 { font-size: 22px; } }",
  "@media (max-width: 640px) { .home-card, .home-step { flex: 1 1 100%; } .home-lead { font-size: 14px; } }"
), collapse = "\n")))

HOME_JS_TAG <- tags$script(HTML(paste(c(
  "(function () {",
  "  function fire(el) {",
  "    var key = el.getAttribute(\"data-nav\");",
  "    if (!key || !window.Shiny) return;",
  "    Shiny.setInputValue(\"nav_target\", key, { priority: \"event\" });",
  "  }",
  "  document.addEventListener(\"click\", function (ev) {",
  "    var el = ev.target && ev.target.closest ? ev.target.closest(\"[data-nav]\") : null;",
  "    if (!el) return;",
  "    ev.preventDefault();",
  "    fire(el);",
  "  });",
  "  document.addEventListener(\"keydown\", function (ev) {",
  "    if (ev.key !== \"Enter\" && ev.key !== \" \" && ev.key !== \"Spacebar\") return;",
  "    var el = ev.target && ev.target.closest ? ev.target.closest(\"[data-nav]\") : null;",
  "    if (!el) return;",
  "    ev.preventDefault();",
  "    fire(el);",
  "  });",
  "  Shiny.addCustomMessageHandler(\"diann_goto\", function (m) {",
  "    var tries = 0;",
  "    (function go() {",
  "      var t = m.anchor ? document.getElementById(m.anchor) : null;",
  "      if (!t && ++tries < 30) { window.requestAnimationFrame(go); return; }",
  "      if (t) t.scrollIntoView({ behavior: \"smooth\", block: \"start\" });",
  "    })();",
  "  });",
  "})();"
), collapse = "\n")))

GH_SVG <- paste0(
  '<svg class="gh-mark" width="18" height="18" viewBox="0 0 16 16" fill="currentColor" aria-hidden="true">',
  '<path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.013 8.013 0 0016 8c0-4.42-3.58-8-8-8z"/>',
  '</svg>')

# header 右上角 GitHub 图标 (两种模式都显示)
home_github_item <- function() {
  tags$li(class = "dropdown gh-item",
    tags$a(href = GUI_REPO_URL, target = "_blank", rel = "noopener noreferrer", class = "gh-link",
           style = "display: flex; align-items: center; height: 50px; padding: 0 14px; color: #fff;",
           title = tr_("项目仓库 (GitHub)"), `aria-label` = tr_("项目仓库 (GitHub)"),
           HTML(GH_SVG)))
}

home_section <- function(title, sub, body) {
  tagList(
    div(class = "home-section",
      div(class = "home-section-title", title),
      if (nzchar(sub)) div(class = "home-section-sub", sub),
      body)
  )
}

home_hero_ui <- function() {
  div(class = "home-hero",
    div(class = "home-hero-brand",
      div(class = "home-mark", "DIA"),
      div(h2(tr_("DIA-NN 控制台")),
          div(class = "home-tagline", tr_("把 DIA-NN 命令行搬进浏览器的一站式工作台")))
    ),
    p(class = "home-lead", tr_("选文件与参数 → 提交 Slurm 或本地作业 → 监控队列 → 下游分析。运行环境、镜像与 AI 模型各自独立配置, 一次设好、长期复用。")),
    div(class = "home-badges",
      span(class = "home-badge", icon("server"), tr_("执行后端：%s", backend_label())),
      uiOutput("home_ready_chip")
    ),
    div(class = "home-cta",
      tags$button(type = "button", class = "btn home-btn-primary", `data-nav` = "analysis",
                  tr_("开始提交分析")),
      tags$button(type = "button", class = "btn home-btn-ghost", `data-nav` = "downstream",
                  tr_("进入结果分析"))
    )
  )
}

home_env_cards_ui <- function(state) {
  if (is.null(state) || !length(state$cards)) return(NULL)
  div(class = "home-cards", lapply(state$cards, function(cd) {
    div(class = "home-card", `data-nav` = cd$nav, role = "button", tabindex = "0",
        `aria-label` = tr_("前往 %s", cd$title),
        div(class = "home-card-head",
            div(class = "home-card-icon", icon(cd$icon)),
            div(class = "home-card-title", cd$title)),
        span(class = paste("home-pill", cd$pill_cls), span(class = "home-dot"), cd$status_label),
        div(class = "home-card-detail", title = cd$detail, cd$detail),
        div(class = "home-card-link", paste0(cd$action, " →")))
  }))
}

home_ready_chip_ui <- function(state) {
  n <- if (is.null(state)) 0L else state$ready
  t <- if (is.null(state)) 4L else state$total
  span(class = "home-badge", icon("circle-check"), tr_("环境就绪 %d/%d", n, t))
}

home_flow_ui <- function() {
  steps <- list(
    list(n = 1L, nav = "env",        title = tr_("准备环境"),     desc = tr_("apptainer 与 DIA-NN 镜像")),
    list(n = 2L, nav = "analysis",   title = tr_("选文件与参数"), desc = tr_("RAW / 谱库 / 输出与参数")),
    list(n = 3L, nav = "monitor",    title = tr_("提交并监控"),   desc = tr_("队列、日志与完成邮件")),
    list(n = 4L, nav = "downstream", title = tr_("下游分析"),     desc = tr_("QC、差异、富集与报告"))
  )
  div(class = "home-flow", lapply(steps, function(s) {
    div(class = "home-step", `data-nav` = s$nav, role = "button", tabindex = "0",
        div(class = "home-step-num", s$n),
        div(class = "home-step-title", s$title),
        div(class = "home-step-desc", s$desc))
  }))
}

home_links_ui <- function() {
  div(class = "home-links",
    # v1.18: 参数速查页已移除 — 直接指向 DIA-NN 官方仓库 (参数文档由官方维护, 不会过期)
    tags$a(class = "home-link", href = DIANN_REPO_URL, target = "_blank", rel = "noopener noreferrer",
           icon("book"), tr_("参数速查 (DIA-NN 官方仓库)")),
    div(class = "home-link", `data-nav` = "changelog", role = "button", tabindex = "0",
        icon("clock-rotate-left"), tr_("更新说明")),
    tags$a(class = "home-link", href = home_doc_url("DIANN_GUI_新手指南.html"),
           target = "_blank", rel = "noopener noreferrer", icon("graduation-cap"), tr_("新手指南")),
    tags$a(class = "home-link", href = home_doc_url("DIANN_GUI_技术手册.md"),
           target = "_blank", rel = "noopener noreferrer", icon("book-open"), tr_("技术手册")),
    tags$a(class = "home-link", href = GUI_REPO_URL, target = "_blank", rel = "noopener noreferrer",
           icon("code-branch"), tr_("项目仓库"))
  )
}

home_footer_ui <- function() {
  conf <- cfg_get("CONFIG_FILE") %||% ""
  who <- Sys.getenv("USER")
  if (!nzchar(who)) who <- Sys.info()[["user"]]
  div(class = "home-footer",
    span(tr_("配置文件：%s", if (nzchar(conf)) conf else tr_("(内置默认)"))),
    span(tr_("运行身份：%s", who)),
    span(tr_("当前版本：%s", GUI_VERSION)),
    tags$a(href = GUI_REPO_URL, target = "_blank", rel = "noopener noreferrer", tr_("GitHub 仓库"))
  )
}

home_ui <- function() {
  div(class = "home-wrap",
    home_hero_ui(),
    home_section(tr_("环境与设置"), tr_("只读摘要; 修改请到「项目环境参数」页"), uiOutput("home_env_cards")),
    home_section(tr_("工作流程"), tr_("四步完成一次分析"), home_flow_ui()),
    home_section(tr_("帮助与资源"), tr_("文档与仓库 (GitHub)"), home_links_ui()),
    home_footer_ui()
  )
}
