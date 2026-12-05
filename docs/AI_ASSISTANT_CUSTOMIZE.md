# AI 助手：实现说明与定制指南

> 对应 diann.gui v1.16 开发分支 · 2026-12-01
> 面向要调整上下文、可读数据或输出格式的维护者。

## 1. 一次审阅发生了什么

1. 入口：提交页「AI 检查当前参数」切到 AI 页签；AI 页签选「当前参数表单 / 历史作业」后点「开始审阅」。
2. 快照：agent_snapshot_draft(p) 或 agent_snapshot_job(jobid) 生成白名单 JSON（见 §2）。
3. 规则：agent_checks_run(p, lang) 跑 R01-R10，得到确定性 findings（中文或英文）。
4. 上下文：agent_context_messages() 拼接系统提示 + 命中文档节 + 快照 + 规则结果 + 用户问题。
5. 请求：agent_http_launch() 后台启动 curl 调 OpenAI 兼容的 /chat/completions；reactivePoll 轮询状态文件。
6. 校验合并：agent_review_finalize() 解析 JSON、校验 schema、按 (rule_id, field) 去重合并规则与模型 findings。
7. 落盘：agent_review_save() 原子写 ai_review/<review_id>.json。
8. 渲染：mod-agent.R 的 output$messages 生成卡片。

## 2. Agent 能读到什么

快照字段（agent-data.R）：
- job：jobid / backend / version / submitted_at；
- diann.params：qvalue、FDR 各层、肽长、漏切、电荷/mz、mass_acc、window、修饰行、bool 开关、cut、report_name、ver 等白名单字段；
- 文件只给 basename 与数量（lib_name、fasta_names、n_fasta、raw_names、n_raw），不给完整路径；
- results / downstream：只有 analysis_params.json 存在时才有（proteins_final、input_rows、n_samples、物种、模块、DE 模式）；
- logs.tail：最多 200 行，路径脱敏；
- unavailable：产物缺失原因（no_downstream / script_unavailable / log_unavailable）。

明确不给：完整定量矩阵、RAW 文件、FASTA 内容、邮箱、项目简介、任务名（默认）、其它用户的作业、输出目录之外的任意文件。

## 3. 调整上下文

### 3.1 加/改文档节（最常用，不改代码）
- 在 inst/agent/docs/*.md 里加一节：以 "## 节id" 开头，正文随意；
- 在 inst/agent/context_rules.json 的对应场景数组里加这个 id；
- 重新安装包（inst 随包分发）并重启应用。

现有场景：param_review、qc_review、de_review、interpret、free_chat。当前 AI 页签固定用 param_review；若想让“有下游产物的历史作业”走 qc_review，在 mod-agent.R 的 run_review 里按 snapshot$downstream 是否为空切换 scenario。

### 3.2 改注入预算
agent-context.R：system 截断 18000 字符、快照 4000 字符、user 16000 字符。超限顺序是先裁文档、再裁快照非核心字段（当前实现是直接截断，若要更精细在此处改）。

### 3.3 让 Agent 看到更多字段
- 在 agent-data.R 的 agent_params_contract() 加字段名与类型；
- 在 agent_public_fields() 加白名单字段；
- 若是作业产物，再加 AGENT_DOWNSTREAM_FIELDS；
- 重新安装。注意：加了路径类字段要自己脱敏，否则会外发完整路径。

### 3.4 改系统提示
inst/agent/prompts/system.zh.md：角色、证据规则、输出 JSON schema、输出语言规则都在这里。改完重新安装。

### 3.5 加确定性规则
- 在 agent-checks.R 写 agent_rule_rNN(p, lang)；
- 用 agent_finding() 返回行，消息用 agent_msg(中文, English, lang)；
- 在 agent_checks_run() 的 fns 列表与 AGENT_RULE_IDS 注册；
- 在 tests/testthat/test-agent-checks.R 加「留空 / 合法 / 非法」用例；
- 重新安装。

### 3.6 报告解读（下游分析，v1.20）

入口：「AI 助手」页签 → 审阅对象选「下游分析报告」→ 填/浏览报告生成目录 → 「开始解读」。
也支持在「结果分析 → ⑥ 生成报告」结果卡点「AI 解读」，跳转 AI 页并预填目录。

一次解读的数据流：
1. `agent_report_resolve()` 定位报告目录（可直接给 analysis_report_*，也可给根目录取最近一次）；
2. `agent_report_read()` 优先读 `analysis_digest.json`（report_build 落盘，zip 携带），
   否则降级解析 `_results/*.csv` 与 `08_summary_report.md`（输出目录行已剔除、路径已脱敏）；
3. `agent_checks_downstream()` 跑 D01-D06 确定性观察规则（蛋白数/缺失率/显著占比/小样本组等）；
4. `agent_snapshot_report()` + `agent_report_digest_text()` 组装上下文（scenario=`interpret`，
   预算 system 16000 / snapshot 5000 / extra 16000 / user 27000；参数审阅预算不变）；
5. `agent_interpret_finalize()` 校验 `diann.gui/interpretation/1` 并用 `review_id` 归档到
   `<报告目录>/ai_review/`（不可写时回退 `~/.diann_gui/ai_reviews`）。

降级链（旧报告/解包报告）：

    analysis_digest.json  ->  _results/*.csv + 08_summary_report.md  ->  仅参数 + md

缺失项写入 digest 的 `unavailable`，卡片与上下文都会明示；D 规则在字段缺失时跳过，不误报。
新增文件：`R/agent-report.R`（定位/解析/快照/文本）、`inst/agent/prompts/system.interpret.zh.md`。
调整 `report_build()` 会额外写 `analysis_digest.json`（失败只 warning，不影响报告）。

## 4. 调整输出

- 输出 JSON 的字段由 system.zh.md 里的 schema 规定；
- agent_review_finalize() 只强校验 summary 与 findings；新增字段要在这里读取并写入 review 对象；
- 审阅 JSON 的字段（schema diann.gui/review/1）在 agent-review.R 的 finalize 里组装，UI 卡片在 mod-agent.R 渲染；
- 想改展示样式：mod-agent.R 的 output$messages；想改权限/保存位置：agent_review_dir()。

## 5. 语言

- 界面语言：所有 UI 文案走 tr_("中文 key")，英文在 inst/i18n/translations.json；test-i18n 会静态扫描，缺一条就失败。右上角语言切换会写配置并 reload，UI 函数按新语言重建。
- AI 输出语言：模型设置里的「回复语言」（配置键 language）。它同时控制：系统指令、R01-R10 规则消息、合并前缀（模型补充/Model supplement）、默认问题。规则消息是确定性的，所以必须双语，不能只靠 prompt。
- 两者独立：界面英文 + 回复中文是允许的组合。

## 6. 调试

手动跑一次审阅（不经过 UI）：

    Rscript -e '.libPaths(c("/tmp/diann_lib", .libPaths())); library(diann.gui);
      cfg <- agent_config_read(); p <- agent_params_defaults(); p$lib <- "";
      r <- agent_review_run(cfg, agent_snapshot_draft(p), agent_checks_run(p, cfg$language),
                            question = "请审阅");
      cat(r$review$summary)'

- 看落盘：~/.diann_gui/ai_reviews/ 或作业目录 ai_review/；
- 看原始请求：agent_http_launch 的临时目录会在完成后清理；调试时可在 agent-async.R 里保留；
- 看应用日志：/tmp/diann_app_3841.log（按实际启动路径）。

## 7. 安全边界

- 只读：模型没有任何写操作；“保存审阅”是服务端行为。
- 白名单：邮箱/项目简介/完整路径/任务名默认不发送；样本名保留。
- 密钥：0600 JSON 配置 + 0600 curl 配置文件，命令行不出现密钥。
- 不自动改参数：AI 只给建议，采纳要人工操作。

## 8. 文件地图

    R/mod-agent.R         AI 页签 UI 与服务端（三入口、设置、卡片）
    R/agent-context.R     上下文组装、输出语言指令、预算
    R/agent-docs.R        文档分节解析与选择
    R/agent-checks.R      R01-R10 规则（中英双语）
    R/agent-data.R        参数契约、脚本→参数映射、快照白名单
    R/agent-http.R        OpenAI 兼容 HTTP（同步）
    R/agent-async.R       后台 curl + 轮询 + 取消
    R/agent-review.R      schema 校验、去重合并、落盘
    R/agent-report.R      报告目录定位、digest 读取/降级、报告快照与上下文文本
    R/agent-config.R      模型配置读写（0600）
    inst/agent/docs/      参数指南与下游文档（可直接编辑）
    inst/agent/context_rules.json  场景→文档节映射（可直接编辑）
    inst/agent/prompts/system.zh.md  参数审阅系统提示与输出 schema
    inst/agent/prompts/system.interpret.zh.md  报告解读系统提示与输出 schema
