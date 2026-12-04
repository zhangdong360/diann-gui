# ============================================================
# mod-agent.R — 「AI 助手」页签 (审阅入口 + 设置 + 结果卡片)
# 界面文案走 tr_() (跟随界面语言); 模型输出语言由模型设置里的 language 控制。
# ============================================================

mod_agent_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      column(7,
        box(title = tr_("审阅设置"), status = "primary", solidHeader = TRUE, width = 12,
          radioButtons(ns("ctx"), tr_("审阅对象"),
                       choices = stats::setNames(c("draft", "job"),
                                                 c(tr_("当前参数表单"), tr_("历史作业"))),
                       inline = TRUE),
          conditionalPanel(
            condition = sprintf("input['%s'] == 'job'", ns("ctx")),
            uiOutput(ns("job_pick"))),
          textAreaInput(ns("question"), tr_("补充问题 (可选)"), height = "60px",
                        placeholder = tr_("例如: 这组参数适合 Astral 数据吗? 蛋白组数偏低可能是什么原因?")),
          div(
            actionButton(ns("run_review"), tr_("开始审阅"), icon = icon("robot"), class = "btn-primary"),
            actionButton(ns("settings"), tr_("模型设置"), icon = icon("gear")),
            actionButton(ns("cancel"), tr_("取消"), icon = icon("stop"))
          )
        )
      ),
      column(5,
        box(title = tr_("模型与状态"), status = "info", solidHeader = TRUE, width = 12,
          uiOutput(ns("status")),
          helpText(tr_("模型设置保存在 ~/.diann_gui/ai_config.json; 审阅只读, 不会回写参数。"))
        )
      )
    ),
    fluidRow(
      box(title = tr_("审阅结果"), status = "primary", solidHeader = TRUE, width = 12,
        uiOutput(ns("messages"))
      )
    )
  )
}

mod_agent_server <- function(id, params) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns
    cfg <- reactiveVal(agent_config_read())
    log_msgs <- reactiveVal(list())
    pending <- reactiveVal(NULL)
    handle <- reactiveVal(NULL)
    busy <- reactiveVal(FALSE)

    output$job_pick <- renderUI({
      reg <- tryCatch(jobs_registry_load(), error = function(e) NULL)
      if (!is.data.frame(reg) || !nrow(reg)) return(helpText(tr_("注册表中没有作业记录。")))
      reg <- utils::tail(reg, 50)
      ch <- stats::setNames(as.character(reg$jobid),
                            paste0("#", reg$jobid, " ", reg[["任务名"]]))
      selectInput(ns("job_id"), tr_("选择作业"), choices = ch, width = "100%")
    })

    output$status <- renderUI({
      if (isTRUE(busy())) {
        return(app_banner(kind = "warn", icon = "spinner", text = tr_("审阅中… 可点「取消」终止。")))
      }
      cfgv <- cfg()
      if (!nzchar(cfgv$base_url)) {
        return(app_banner(kind = "info", icon = "circle-info",
                          text = tr_("尚未配置模型: 点「模型设置」填写 base_url / model / key。")))
      }
      tags$div(class = "model-chip",
               status_pill(tr_("已连接"), "ok"),
               tags$span(class = "model-chip-name", cfgv$model),
               tags$span(class = "model-chip-meta",
                         sprintf("@ %s · %ss", agent_base_url_host(cfgv$base_url), cfgv$timeout_s)))
    })

    sev_class <- function(s) switch(s, blocker = "danger", warning = "warning", "info")

    output$messages <- renderUI({
      lg <- log_msgs()
      if (!length(lg)) {
        return(div(class = "empty-state",
                   tags$span(class = "empty-icon", shiny::icon("robot")),
                   div(tr_("尚无审阅结果。")),
                   div(class = "an-hint", tr_("选择审阅对象后点击「开始审阅」。"))))
      }
      tags$div(lapply(lg, function(m) {
        if (identical(m$role, "user")) {
          return(div(class = "chat-row chat-user",
                     div(class = "chat-bubble", tags$b(tr_("问题: ")), m$text)))
        }
        if (!is.null(m$error)) {
          return(div(class = "chat-row chat-assistant",
                     div(class = "review-card",
                         tags$h4(tr_("审阅失败")),
                         div(class = "review-meta", m$error))))
        }
        rv <- m$review
        kk <- function(s) switch(s, blocker = "danger", warning = "warn", "info")
        div(class = "chat-row chat-assistant",
            div(class = "review-card",
                tags$h4(rv$summary),
                div(class = "review-meta",
                    sprintf(tr_("模型: %s | 用时: %.1fs | 规则版本: %s | confidence: %s"),
                            rv$model, (rv$elapsed_ms %||% 0) / 1000,
                            rv$rules_version, rv$confidence %||% "medium")),
                tags$ul(lapply(rv$findings, function(f) tags$li(
                  status_pill(f$severity, kk(f$severity)),
                  tags$span(tags$b(f$field), " — ", f$message)))),
                if (!is.null(m$file)) div(class = "review-file", sprintf(tr_("已存档: %s"), m$file))))
      }))
    })

    show_settings <- function() {
      cur <- cfg()
      showModal(modalDialog(
        title = tr_("模型设置 (OpenAI 兼容客户端)"),
        textInput(ns("cfg_url"), tr_("Base URL"), value = cur$base_url,
                  placeholder = "http://172.16.72.1:18080/v1"),
        textInput(ns("cfg_model"), tr_("Model"), value = cur$model,
                  placeholder = tr_("服务端要求的完整 model id")),
        passwordInput(ns("cfg_key"), tr_("API Key (留空保持不变)"), value = ""),
        numericInput(ns("cfg_timeout"), tr_("超时 (秒)"), value = cur$timeout_s, min = 5, max = 600),
        selectInput(ns("cfg_lang"), tr_("回复语言"),
                    choices = stats::setNames(c("zh", "en"), c("中文", "English")),
                    selected = cur$language %||% "zh"),
        checkboxInput(ns("cfg_thinking"), tr_("关闭思考模式 (Qwen/llama.cpp)"),
                      value = cur$disable_thinking),
        footer = tagList(modalButton(tr_("关闭")),
                         actionButton(ns("cfg_test"), tr_("测试连接")),
                         actionButton(ns("cfg_save"), tr_("保存"), class = "btn-primary"))
      ))
    }
    observeEvent(input$settings, show_settings())

    cfg_from_inputs <- function() {
      cur <- cfg()
      key <- if (nzchar(input$cfg_key %||% "")) input$cfg_key else cur$api_key
      agent_config_normalize(list(base_url = input$cfg_url, model = input$cfg_model,
                                  api_key = key,
                                  timeout_s = input$cfg_timeout %||% cur$timeout_s,
                                  disable_thinking = isTRUE(input$cfg_thinking),
                                  language = input$cfg_lang %||% cur$language))
    }

    observeEvent(input$cfg_save, {
      new <- cfg_from_inputs()
      r <- tryCatch({ agent_config_write(new); TRUE }, error = function(e) e)
      if (isTRUE(r)) {
        cfg(agent_config_read()); removeModal()
        showNotification(tr_("模型设置已保存"), type = "message")
      } else {
        showNotification(sprintf(tr_("保存失败: %s"), conditionMessage(r)), type = "error")
      }
    })

    observeEvent(input$cfg_test, {
      new <- cfg_from_inputs()
      t <- shiny::withProgress(agent_config_test(new), message = tr_("测试连接…"), value = 0.5)
      if (isTRUE(t$ok)) {
        showNotification(sprintf(tr_("连接成功 (%.0f ms)%s"), t$elapsed_ms,
                                 if (!isTRUE(t$model_match)) tr_("; 注意: 模型名不在 /models 列表") else ""),
                         type = "message")
      } else {
        showNotification(sprintf(tr_("连接失败: %s"), t$message %||% t$error %||% ""), type = "error")
      }
    })

    observeEvent(input$run_review, {
      if (isTRUE(busy())) {
        showNotification(tr_("已有审阅在进行"), type = "warning"); return()
      }
      cfgv <- cfg()
      if (!nzchar(cfgv$base_url)) { show_settings(); return() }
      if (identical(input$ctx, "draft")) {
        snap <- agent_snapshot_draft(params())
        p <- params(); out_dir <- NULL
      } else {
        r <- agent_snapshot_job(input$job_id)
        if (!isTRUE(r$ok)) {
          showNotification(tr_("无法读取该作业 (可能已被清理)"), type = "error"); return()
        }
        snap <- r$snapshot; p <- r$p; out_dir <- r$out_dir
      }
      checks <- agent_checks_run(p, lang = cfgv$language)
      q <- trimws(input$question %||% "")
      msgs <- agent_context_messages("param_review", snap, checks,
                                     question = if (nzchar(q)) q else NULL,
                                     lang = cfgv$language)
      h <- agent_http_launch(cfgv, msgs, max_tokens = cfgv$max_tokens)
      if (!isTRUE(h$ok)) {
        showNotification(sprintf(tr_("启动失败: %s"), h$error %||% "unknown"), type = "error"); return()
      }
      pending(list(snapshot = snap, checks = checks,
                   question = if (nzchar(q)) q else NULL, out_dir = out_dir))
      handle(h); busy(TRUE)
      log_msgs(c(log_msgs(), list(list(role = "user",
                                       text = if (nzchar(q)) q else tr_("审阅当前参数/作业")))))
    })

    poll <- reactivePoll(500, session,
      checkFunc = function() {
        h <- handle(); if (is.null(h)) "" else as.character(file.exists(h$status))
      },
      valueFunc = function() {
        h <- handle(); if (is.null(h)) NULL else agent_http_poll(h)
      })

    observeEvent(poll(), {
      r <- poll()
      if (is.null(r) || !isTRUE(r$done)) return()
      h <- handle(); pd <- pending()
      if (is.null(h) || is.null(pd)) return()
      res <- agent_review_finalize(cfg(), pd$snapshot, pd$checks, r$result, pd$question,
                                   lang = cfg()$language)
      agent_http_cleanup(h); handle(NULL); busy(FALSE)
      if (!isTRUE(res$ok)) {
        log_msgs(c(log_msgs(), list(list(role = "assistant", error = res$message))))
        showNotification(res$message, type = "error")
        pending(NULL); return()
      }
      f <- tryCatch(agent_review_save(res$review, pd$out_dir), error = function(e) NULL)
      log_msgs(c(log_msgs(), list(list(role = "assistant", review = res$review, file = f))))
      pending(NULL)
    })

    observe({
      if (!isTRUE(busy())) return()
      shiny::invalidateLater(1000, session)
      h <- handle(); if (is.null(h)) return()
      if (as.numeric(difftime(Sys.time(), h$started, units = "secs")) > h$timeout_s + 20) {
        agent_http_cancel(h); agent_http_cleanup(h)
        handle(NULL); busy(FALSE); pending(NULL)
        showNotification(tr_("审阅超时, 已取消"), type = "error")
      }
    })

    observeEvent(input$cancel, {
      h <- handle()
      if (!is.null(h)) { agent_http_cancel(h); agent_http_cleanup(h) }
      handle(NULL); busy(FALSE); pending(NULL)
      showNotification(tr_("已取消"), type = "message")
    })
  })
}
