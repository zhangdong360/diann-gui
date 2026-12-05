# diann.gui AI 辅助设计（v3 草案）

> 2026-12-01 · 对应 diann.gui 1.15.1
> v3 决策：GUI 内置 chat（主入口）+ 参数/文档上下文注入 + 确定性参数检查 + 只读数据接口（外部 agent 备用出口）。
> 模型侧统一走 OpenAI 兼容客户端协议（base_url + model + key），不把 diann.gui 做成模型服务。

## 1. 三个出口，一个数据底座

| 出口 | 使用者 | 形态 | 必要性 |
|---|---|---|---|
| GUI 内置 chat | 新手 / 熟手 | Shiny 聊天面板 + "AI 检查当前参数"按钮 | 主路径 |
| 只读 HTTP/JSON API | 外部智能体、脚本 | /api/v1/*，Bearer token，OpenAPI 描述 | 备用/加分 |
| MCP 适配器（可选） | Claude Desktop / Cursor | stdio 或 HTTP | v1.17 可选 |

三者共用 agent-data（作业/表单快照）、agent-docs（参数与下游文档检索）、agent-checks（确定性规则）。

## 2. 架构

~~~
Shiny UI
 ├─ 提交页「AI 检查当前参数」按钮 ─┐
 ├─ 作业详情「AI 审核本作业」按钮 ─┤
 └─ 侧栏「AI 助手」页签 ───────────┘
                 │
        mod-agent.R（聊天 UI：消息列表 / 输入框 / 严重度卡片 / 设置弹窗）
                 │
        agent-chat.R（会话循环：组装上下文 → POST /chat/completions → 渲染）
                 │
   ┌─────────────┼──────────────────┐
   │             │                  │
agent-context  agent-checks     agent-data
（上下文注入）  （确定性规则）    （作业/表单快照）
   │
agent-docs（参数说明 / 下游文档检索，按需注入）
~~~

## 3. 模型接入：OpenAI 兼容客户端

设置弹窗字段：provider 预设（DeepSeek / 通义 / OpenAI / Ollama / vLLM / 自定义）、base_url、model、api_key、timeout、max_tokens、"测试连接"。

- 请求：POST {base_url}/chat/completions，body 含 model、messages、temperature、max_tokens；需要工具调用时再加 tools。
- 密钥：只保存在服务端 ~/.diann_gui/ai_config.R（0600），或仅当前会话（不落盘）；UI 只显示掩码；不写日志、不入 RDS、不进作业脚本；环境变量 DIANN_GUI_AI_KEY 优先。
- 本地模型：Ollama/vLLM 的 OpenAI 兼容端口，key 留空即可，内网部署天然支持。
- HTTP 实现：curl R 包优先，回退系统 curl(1)；jsonlite 提升为 Imports。
- 不实现 OpenAI 兼容服务端（见 §9）。

## 4. 上下文注入（agent-docs + agent-context）

### 4.1 参数说明（DIA-NN）

许可约束：v1.13 起包内不再分发 DIA-NN 文档（版权归作者），参数速查读用户自备的 DIANN_param_reference.md（param_doc_path()）。因此"把参数说明注入上下文"沿用同一机制，三选一：

1. 读用户本地 DIANN_param_reference.md（与参数速查同源，零额外工作）；
2. 项目自带一份自写的参数指南（不复制官方原文，只写要点与常见坑），放 inst/agent/diann_params.zh.md；
3. 两者合并：自写指南为主，命中参数时附官方 desc 摘录（用户本机文件）。

推荐 2+3：自写指南解决"包里没有文档"，也避免许可风险；官方摘录只在用户本机存在时使用。

### 4.2 下游分析文档

新增 inst/agent/downstream_docs.md（自有版权，随包分发）：过滤、插补（MNAR/MAR/seqKNN）、中位数归一化、ComBat、limma 设计、GO/KEGG 的适用条件与参数含义。

### 4.3 检索与注入

- 确定性检索：按参数 flag、中文名、关键词匹配；不引入向量库。
- 每次注入：系统提示（角色/规则/输出 schema）+ 当前表单参数或作业快照 + 命中参数文档 top-k（≤ 6k tokens）+ 下游文档片段（按问题触发）+ 会话历史（滑动窗口）。
- 版本敏感：从所选 SIF 解析 DIA-NN 版本，注入对应版本说明（1.8 与 2.0 默认值不同）。
- 超预算：先裁历史，再裁文档，最后裁快照明细；快照核心统计不裁。

## 5. 确定性检查（agent-checks）

规则由 R 端执行，模型只解释，输出 {rule_id, severity(blocker|warning|info), field, evidence, message}：

- 酶/固定修饰/可变修饰 与 --lib 文库一致性；
- --qvalue（前体 FDR）与 --pg-qvalue（蛋白组 FDR）是否混淆/异常；
- --met-excision 与实验设计（N 端甲硫氨酸）；
- --cut、missed cleavages、--min-pep-length/--max-pep-length；
- --mass-acc/--mass-acc-ms1/--window 与仪器（Astral/timsTOF/Orbitrap）；
- --quantification-strategy、--use-quant、--matrix-spec-q；
- --fasta 与 --lib 的必需/互斥关系、无库时 gen-spec-lib；
- 线程 ≤ 分配核数；输出目录可写；--out 与既有产物冲突；
- 下游：过滤阈值与 --min-pep-length、插补方法适用性、组样本量 vs limma 检验力。

规则库单独文件 + 单测，论文里可写成"确定性参数审阅规则"。

## 6. 聊天交互

- 提交页：按钮"AI 检查当前参数"→ 收集表单值（draft 快照，无 jobid）→ 带参数文档 → 返回分级问题卡；"采纳建议"只做高亮定位，不自动改值。
- 作业详情：按钮"AI 审核本作业"→ 快照含结果/日志/QC → 审核卡 + "保存为审核记录"（写 ai_review/）。
- 侧栏 AI 助手：自由问答；顶部选择上下文（当前表单 / 某作业 / 无）；支持重新解读。
- 渲染：summary + findings 卡片（severity 颜色）+ next_steps + "AI 生成，需人工复核"角标；原文 JSON 可折叠查看。
- 会话状态：每会话独立 reactiveVal；不跨用户共享；清空按钮。

## 7. 数据层（agent-data）

agent_snapshot(jobid = NULL, form = NULL)：有 jobid 取注册表+产物；无 jobid 取当前表单（draft）。

~~~
{"schema":"diann.gui/snapshot/1","kind":"job|draft|report",
 "job":{...},"diann":{"command":"...","params":{"f":"...","qvalue":"0.01"}},
 "results":{"precursors":81234,"protein_groups":6120,"per_run":[...]},
 "downstream":{"params":{...},"qc":{...},"de":{...}},
 "logs":{"tail":"..."},"sources":{"results.precursors":"report.tsv"}}
~~~

裁剪：快照 ≤ 5 KB；明细表默认 50 行、硬上限 500；矩阵不进上下文。

v1.20：kind=report 快照用于「下游分析报告解读」——只含报告目录 basename、参数白名单、
预处理/QC 统计、差异每对比显著数与 top 行、富集条目数；完整明细以 context extra 注入
（受 extra 预算截断），不进快照 JSON。

## 8. 安全与合规

- 服务端只在该用户点击时向用户配置的 base_url 发请求，不内置任何外部地址。
- 默认只发参数、统计量、日志片段；样本名可映射 S01…；明细需显式开启并记录字段。
- 审计：~/.diann_gui/ai_audit.jsonl（时间、base_url 主机、模型、jobid、token 数、发送字段清单）；密钥原文永不入日志。
- 留档：<out_dir>/ai_review/<review_id>.json，含模型、prompt 版本、规则命中、结论、用户；参数审阅 schema=diann.gui/review/1，报告解读 schema=diann.gui/interpretation/1；作业详情可查看；HTML 报告附录可嵌入。
- 标注"AI 生成，需人工复核"；采纳建议不自动改参数。

## 9. 要不要做成 OpenAI 兼容的模型端点？

结论：不做主路径，可作为可选薄代理（v1.18+）。

- OpenAI 兼容有两种角色：客户端（我们调模型）与服务端（别人调我们）。内置 chat 需要的是客户端，任何供应商/本地模型都能接，已经满足"开放给各大 AI"。
- 把 diann.gui 做成模型端点 = 反向代理上游模型。它不增加智能，只改变"谁渲染聊天"；代价是密钥托管、SSE 流式、限流、鉴权、超时。且外部聊天客户端看不到当前表单，"检查当前参数"仍需内置 UI。
- 若确有需求（Open WebUI/LobeChat 接入），做一层薄代理：/v1/chat/completions 注入上下文后转发，明确"仅转发、不留存"。作为加分项，不作为论文主贡献。

## 10. 论文表述

内置 chat 会重新引入"效果如何"的追问。控制方式：

- 把判定交给确定性规则，chat 只做解释与组织 → 评价规则覆盖率/误报率，不做模型 benchmark；
- 小型可用性评估（10–20 个历史作业，专家盲评建议是否有用/有无错误）作为补充；
- 论文用"AI 辅助审阅（AI-assisted review）"，不用"AI 自动分析"。

Methods 句（中文，可扩写）：

> 在图形界面中，用户可对当前参数表单或任一历史作业发起 AI 审阅：系统将表单参数（或作业快照，含 DIA-NN 参数、主报告摘要、日志与下游 QC 指标）、命中的 DIA-NN 参数说明与下游分析文档片段注入上下文，交由用户自行配置的 OpenAI 兼容模型服务（支持内网 Ollama/vLLM 部署）生成分级审阅意见；同时，一组确定性规则在服务端先行校验酶与修饰一致性、FDR 设置、质量精度与采集窗口等关键项，模型仅对规则结果与数据作出解释。审阅意见以 JSON 归档于作业输出目录的 ai_review/ 并附于 HTML 报告；服务端不向任何未配置的外部地址发送数据。

## 11. 代码落点

~~~
R/agent-config.R    模型配置读写、密钥权限、连接测试
R/agent-docs.R      参数/下游文档加载与检索
R/agent-checks.R    确定性规则
R/agent-data.R      作业/表单快照
R/agent-chat.R      会话循环（OpenAI 兼容客户端）
R/agent-api.R       只读 HTTP/JSON 端点（可选）
R/mod-agent.R       Shiny 聊天模块与按钮
inst/agent/         自写参数指南、下游文档、输出 schema
tests/testthat/test-agent-*.R
~~~

改动：NAMESPACE 导出；DESCRIPTION 加 jsonlite/curl；ui.R 页签与按钮；server.R 注册；i18n 文案；版本 1.16.0。

## 12. 路线

| 版本 | 内容 |
|---|---|
| 1.16.0 | 快照 + 文档检索 + 规则 + 设置/连接测试 + 提交页审阅（draft） |
| 1.16.x | 作业详情审阅 + 留档 + 报告附录 |
| 1.17.0 | 只读 API + OpenAPI + 示例脚本（外部 agent） |
| 1.18.0 | 可选 MCP / OpenAI 兼容薄代理；可用性评估 |
