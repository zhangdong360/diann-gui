# DIA-NN 参数指南（diann.gui 内置，供 AI 审阅注入）

> 自编要点，不复制官方文档；官方参数参考请由用户自行获取。
> 每个二级标题的 id 供 context_rules.json 引用。

## diann_core
DIA-NN 的核心输入是 RAW 文件（--f 或 --dir-all）、光谱库（--lib）或 FASTA（--fasta）。
有库时走库搜索；无库时必须提供 FASTA 并用 --fasta-search 或 --gen-spec-lib 建库。
--out 指定主报告路径，--matrices 导出蛋白/基因矩阵供下游分析。

## fdr
--qvalue 是前体 FDR，默认 0.01，常用 0.01；显式设置不建议高于 0.05。
--quant-qvalue、--protein-quant-qvalue、--matrix-qvalue 是定量与矩阵层面的过滤，
通常不应大于前体 FDR。留空表示使用 DIA-NN 自动值。

## input
--lib 与 --fasta 至少要有一个；两者都为空时无法搜库。
--ref 是校准库（可选）。--temp 指定临时目录，大项目建议指向本地盘。
--dir-all 递归扫描目录，--f 可重复指定多个文件。

## mods
--var-mod 与 --fixed-mod 的格式是「名称,质量,位点」，三段都要填，例如
UniMod:35,15.994915,M。--var-mods 控制每条肽最多允许的可变修饰数。
--met-excision 表示 N 端甲硫氨酸切除，默认开启；与实验设计不符时应关闭。

## enzyme
--cut 指定酶切规则（如 K*,R*），只在 FASTA 搜索/建库时生效；
使用光谱库时酶信息来自库本身，设置 --cut 通常不会改变搜库行为。
--missed-cleavages 常见 0-3。

## peptide
--min-pep-len 与 --max-pep-len 应满足 min <= max，常见范围 5-50；
过短会增加随机匹配，过长会漏掉短肽。
--min-pr-charge/--max-pr-charge 与前体 m/z 范围应覆盖实际采集窗口。

## mass
--mass-acc（MS2）与 --mass-acc-ms1（MS1）留空表示自动；常见 10-50 ppm。
--window 是提取窗口，常见 5-20，需与仪器和采集方法匹配（Astral/timsTOF/Orbitrap 不同）。
--min-peak、--rt-window、--im-window 影响谱图提取灵敏度与速度。

## output
--out 的主报告默认写到输出目录；同名文件已存在时应先归档。
--matrices 生成 pg_matrix 供下游 QC/差异分析；--individual-reports 生成逐样本报告。
输出目录必须存在且当前用户可写。

## convert
--convert 只做 RAW 转 DIA，不搜库；此时 qvalue、修饰、肽长等分析参数会被忽略。
