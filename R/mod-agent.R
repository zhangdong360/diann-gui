# ============================================================
# mod-agent.R — 「AI 助手」页签 (审阅/解读入口 + 设置 + 结果卡片)
# 界面文案走 tr_() (跟随界面语言); 模型输出语言由模型设置里的 language 控制。
# v1.20: 增加第三种入口「下游分析报告解读」(输入报告目录 -> 读取 digest -> 模型解读)
# ============================================================

mod_agent_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      column(7,
        box(title = tr_("审阅设置"), status = "primary", solidHeader = TRUE, width = 12,
          radioButtons(ns("ctx"), tr_("审阅对象"),
                       choices = stats::setNames(
                         c("draft", "job", "report"),
                         c(tr_("当前参数表单"), tr_("历史作业"), tr_("下游分析报告"))),
                       inline = TRUE),
          conditionalPanel(
            condition = sprintf("input['%s'] == 'job'", ns("ctx")),
            uiOutput(ns("job_pick"))),
          conditionalPanel(
            condition = sprintf("input['%s'] == 'report'", ns("ctx")),
            div(class = "agent-report-picker",
              shinyDirButton(ns("report_dir_pick"), tr_("浏览目录"), tr_("选择报告生成目录")),
              textInput(ns("report_dir"),
                        tr_("报告生成目录 (可填报告根目录, 自动选最近一次):"),
                        placeholder = "/path/to/analysis_report_YYYYmmdd_HHMMSS"),
              uiOutput(ns("report_pick")),
              uiOutput(ns("report_resolve")))),
          textAreaInput(ns("question"), tr_("补充问题 (可选)"), height = "60px",
                        placeholder = tr_("例如: 这组参数适合 Astral 数据吗? 蛋白组数偏低可能是什么原因?")),
          div(
            actionButton(ns("run_review"), tr_("开始审阅"), icon = icon("robot"), class = "btn-primary"),
            actionButton(ns("settings"), tr_("模型设置"), icon = icon("gear")),
            actionButton(ns("cancel"), tr_("取消"), icon = icon("stop")))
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

mod_agent_server <- function(id, params, volumes, report_prefill = NULL) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns
    cfg <- reactiveVal(agent_config_read())
    log_msgs <- reactiveVal(list())
    pending <- reactiveVal(NULL)
    handle <- reactiveVal(NULL)
    busy <- reactiveVal(FALSE)

    is_report <- reactive(identical(input$ctx %||% "draft", "report"))

    # 报告目录浏览 (shinyFiles; 与结果分析页同一套 volumes)
    shinyDirChoose(input, "report_dir_pick", roots = volumes)
    observeEvent(input$report_dir_pick, {
      p <- shinyFiles::parseDirPath(volumes, input$report_dir_pick)
      if (length(p)) updateTextInput(session, "report_dir", value = as.character(p))
    })

    agent_report_error_text <- function(code) {
      switch(as.character(code %||% ""),
             report_dir_missing = tr_("目录不存在或为空。"),
             report_dir_empty = tr_("该目录下没有 analysis_report_* 报告。"),
             report_dir_invalid = tr_("该目录不是分析报告目录（缺少 report.html / analysis_params.json）。"),
             report_dir_unreadable = tr_("目录不可读（权限不足）。"),
             report_digest_unavailable = tr_("无法读取该报告的结构化结果。"),
             tr_("报告目录不可用。"))
    }

    # 报告目录解析 (debounce 后只做轻量检查, 不读取文件内容)
    report_dir_in <- shiny::debounce(reactive(trimws(input$report_dir %||% "")), 600)
    report_res <- reactive({
      d <- report_dir_in()
      if (!nzchar(d)) return(NULL)
      agent_report_resolve(d)
    })

    output$report_resolve <- renderUI({
      if (!isTRUE(is_report())) return(NULL)
      d <- trimws(input$report_dir %||% "")
      if (!nzchar(d)) {
        return(helpText(tr_("填写或浏览报告生成目录；留空不会发起请求。")))
      }
      r <- report_res()
      if (is.null(r)) return(NULL)
      if (!isTRUE(r$ok)) {
        return(app_banner(kind = "warn", icon = "triangle-exclamation",
                          text = agent_report_error_text(r$error)))
      }
      app_banner(kind = "info", icon = "folder-open",
                 text = sprintf(tr_("已定位报告: %s"), basename(r$dir)))
    })

    output$report_pick <- renderUI({
      if (!isTRUE(is_report())) return(NULL)
      r <- report_res()
      # v1.20.1: 候选只有 1 个时也不再卸载控件。此前条件是 <2 就 renderUI(NULL),
      # 而选中某个报告会把 report_dir 改成该目录、重解析后正好只剩 1 个候选,
      # 于是"选完下拉就消失", 用户无法再切换报告。
      if (is.null(r) || !isTRUE(r$ok) || length(r$candidates) < 1L) return(NULL)
      ch <- stats::setNames(
        vapply(r$candidates, function(x) as.character(x$dir), character(1)),
        vapply(r$candidates, function(x)
          if (is.na(x$generated_at) || !nzchar(x$generated_at)) as.character(x$name)
          else sprintf("%s · %s", x$name, x$generated_at), character(1)))
      selectInput(ns("report_pick"), tr_("选择报告 (按时间, 默认最新):"),
                  choices = ch, selected = as.character(r$dir), width = "100%")
    })

    observeEvent(input$report_pick, {
      d <- input$report_pick %||% ""
      if (nzchar(d)) updateTextInput(session, "report_dir", value = as.character(d))
    })

    if (!is.null(report_prefill)) {
      observeEvent(report_prefill(), {
        d <- report_prefill()
        if (is.null(d) || !length(d) || !nzchar(d)) return()
        updateRadioButtons(session, "ctx", selected = "report")
        updateTextInput(session, "report_dir", value = as.character(d))
      }, ignoreNULL = TRUE)
    }

    # 切换入口时更新按钮与占位文案
    observeEvent(input$ctx, {
      if (isTRUE(is_report())) {
        updateActionButton(session, "run_review", label = tr_("开始解读"),
                           icon = shiny::icon("lightbulb"))
        updateTextAreaInput(session, "question",
          placeholder = tr_("例如: 重点解读差异蛋白与富集结果? 这组数据能下什么结论?"))
      } else {
        updateActionButton(session, "run_review", label = tr_("开始审阅"),
                           icon = shiny::icon("robot"))
        updateTextAreaInput(session, "question",
          placeholder = tr_("例如: 这组参数适合 Astral 数据吗? 蛋白组数偏低可能是什么原因?"))
      }
    })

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
        return(app_banner(kind = "warn", icon = "spinner",
                          text = if (isTRUE(is_report()))
                            tr_("解读中… 可点「取消」终止。") else tr_("审阅中… 可点「取消」终止。")))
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

    agent_interpret_card <- function(iv, file = NULL) {
      kk <- function(s) switch(s, warning = "warn", "info")
      div(class = "chat-row chat-assistant",
          div(class = "review-card",
              tags$h4(iv$summary),
              div(class = "review-meta",
                  sprintf(tr_("模型: %s | 用时: %.1fs | 规则版本: %s | confidence: %s"),
                          iv$model %||% "", (iv$elapsed_ms %||% 0) / 1000,
                          iv$rules_version %||% "", iv$confidence %||% "medium")),
              if (agent_chr1(iv$digest_generated_at) && nzchar(iv$digest_generated_at))
                div(class = "review-meta",
                    sprintf(tr_("报告生成时间: %s"), iv$digest_generated_at)),
              tags$div(lapply(iv$sections %||% list(), function(s)
                tagList(tags$h5(s$title), tags$p(s$body)))),
              if (length(iv$next_steps)) tags$div(
                tags$h5(tr_("下一步建议")),
                tags$ol(lapply(iv$next_steps, tags$li))),
              if (length(iv$findings)) tags$ul(lapply(iv$findings, function(f)
                tags$li(status_pill(f$severity, kk(f$severity)),
                        tags$span(tags$b(f$field %||% ""), " — ", f$message)))),
              div(class = "review-meta", tr_("AI 生成，需人工复核。")),
              if (!is.null(file)) div(class = "review-file",
                                      sprintf(tr_("已存档: %s"), file))))
    }

    output$messages <- renderUI({
      lg <- log_msgs()
      if (!length(lg)) {
        hint <- if (isTRUE(is_report()))
          tr_("选择「下游分析报告」并填写报告目录后点击「开始解读」。")
        else tr_("选择审阅对象后点击「开始审阅」。")
        return(div(class = "empty-state",
                   tags$span(class = "empty-icon", shiny::icon("robot")),
                   div(tr_("尚无结果。")),
                   div(class = "an-hint", hint)))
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
        if (!is.null(m$interpret)) return(agent_interpret_card(m$interpret, m$file))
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
      q <- trimws(input$question %||% "")
      qv <- if (nzchar(q)) q else NULL

      if (isTRUE(is_report())) {
        r <- agent_report_resolve(input$report_dir %||% "")
        if (!isTRUE(r$ok)) {
          showNotification(agent_report_error_text(r$error), type = "error"); return()
        }
        rd <- shiny::withProgress(message = tr_("正在读取报告结果…"), value = 0.3, {
          agent_report_read(r$dir)
        })
        if (!isTRUE(rd$ok)) {
          showNotification(agent_report_error_text(rd$error), type = "error"); return()
        }
        dg <- rd$digest
        checks <- agent_checks_downstream(dg, lang = cfgv$language)
        snap <- agent_snapshot_report(dg)
        extra <- agent_report_digest_text(dg, max_chars = 16000L)
        msgs <- agent_context_messages("interpret", snap, checks, question = qv,
                                       lang = cfgv$language, extra = extra,
                                       history = agent_history_from_log(
                                         log_msgs(), max_turns = 6L,
                                         budget = agent_context_budget("interpret")$history))
        # 解读输出较长: 至少给 4096 tokens, 避免 JSON 被截断
        h <- agent_http_launch(cfgv, msgs,
                               max_tokens = max(as.integer(cfgv$max_tokens %||% 2048L), 4096L))
        if (!isTRUE(h$ok)) {
          showNotification(sprintf(tr_("启动失败: %s"), h$error %||% "unknown"), type = "error"); return()
        }
        chars_sent <- sum(nchar(vapply(msgs, function(m) as.character(m$content), character(1))))
        pending(list(mode = "interpret", snapshot = snap, checks = checks,
                     question = qv, out_dir = r$dir, digest = dg, chars_sent = chars_sent))
        handle(h); busy(TRUE)
        log_msgs(c(log_msgs(), list(list(
          role = "user",
          text = if (!is.null(qv)) qv else sprintf(tr_("解读报告 %s"), basename(r$dir))))))
        return()
      }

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
      msgs <- agent_context_messages("param_review", snap, checks, question = qv,
                                     lang = cfgv$language,
                                     history = agent_history_from_log(
                                       log_msgs(), max_turns = 6L,
                                       budget = agent_context_budget("param_review")$history))
      h <- agent_http_launch(cfgv, msgs, max_tokens = cfgv$max_tokens)
      if (!isTRUE(h$ok)) {
        showNotification(sprintf(tr_("启动失败: %s"), h$error %||% "unknown"), type = "error"); return()
      }
      pending(list(mode = "review", snapshot = snap, checks = checks,
                   question = qv, out_dir = out_dir))
      handle(h); busy(TRUE)
      log_msgs(c(log_msgs(), list(list(role = "user",
                                       text = if (!is.null(qv)) qv else tr_("审阅当前参数/作业")))))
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
      res <- if (identical(pd$mode, "interpret")) {
        agent_interpret_finalize(cfg(), pd$snapshot, pd$checks, r$result, pd$question,
                                 lang = cfg()$language, chars_sent = pd$chars_sent)
      } else {
        agent_review_finalize(cfg(), pd$snapshot, pd$checks, r$result, pd$question,
                              lang = cfg()$language)
      }
      agent_http_cleanup(h); handle(NULL); busy(FALSE)
      if (!isTRUE(res$ok)) {
        log_msgs(c(log_msgs(), list(list(role = "assistant", error = res$message))))
        showNotification(res$message, type = "error")
        pending(NULL); return()
      }
      # v1.20.1: 修补过的 JSON 必须显式告知 (此前 repaired 被丢弃, 截断后的
      # 半截结论和完整结论在界面上完全一样)。
      .rep <- res$interpretation$repaired %||% res$review$repaired %||% NULL
      if (!is.null(.rep))
        showNotification(
          tr_("模型输出被截断，已自动修补 JSON (%s)；末尾结论可能缺失，请核对原文。", .rep),
          type = "warning", duration = 12)
      if (identical(pd$mode, "interpret")) {
        f <- tryCatch(agent_review_save(res$interpretation, pd$out_dir),
                      error = function(e) NULL)
        log_msgs(c(log_msgs(), list(list(role = "assistant", interpret = res$interpretation,
                                         file = f))))
      } else {
        f <- tryCatch(agent_review_save(res$review, pd$out_dir), error = function(e) NULL)
        log_msgs(c(log_msgs(), list(list(role = "assistant", review = res$review, file = f))))
      }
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
