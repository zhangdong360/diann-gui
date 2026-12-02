# ============================================================
# agent-data.R — 参数契约、命令解析映射与快照
#
# 参数契约以 server.R params_ready() 的键名为准 (mbr 在 p 里叫 reanalyse)。
# 白名单序列化: 邮箱、项目简介、完整路径、任务名默认都不外发。
# ============================================================

AGENT_SNAPSHOT_SCHEMA <- "diann.gui/snapshot/1"

# 规则与快照需要的全部字段 (name -> 类型)
agent_params_contract <- function() {
  c(
    job_name = "chr", partition = "chr", threads = "num", mem_gb = "num", time_h = "num",
    sif = "chr", apptainer_bin = "chr", ver = "chr", backend = "chr",
    raw_mode = "chr", raws = "chrvec", raw_dir = "chr", lib = "chr", ref = "chr",
    fastas = "chrvec", temp = "chr", out_dir = "chr", report_name = "chr", out_file = "chr",
    verbose = "num", qvalue = "num", convert_only = "bool", cont_exclude = "bool",
    cont_tag = "chr", extra = "chr",
    var_mods_max = "num", var_mod_rows = "list", fixed_mod_rows = "list",
    use_cut = "bool", cut = "chr",
    gen_spec_lib = "bool", out_lib = "chr", fasta_search = "bool",
    mbr = "bool", reanalyse = "bool",
    rt_prof = "bool", peptidoforms = "bool", proteoforms = "bool", matrices = "bool",
    indiv_reports = "bool", unimod4 = "bool", met_excision = "bool", reannotate = "bool",
    mass_acc = "num", mass_acc_ms1 = "num", window = "num", min_peak = "num",
    rt_window = "num", im_window = "num",
    quant_qvalue = "num", protein_quant_qvalue = "num", matrix_qvalue = "num",
    missed_cleavages = "num", min_pep_len = "num", max_pep_len = "num",
    min_pr_mz = "num", max_pr_mz = "num", min_pr_charge = "num", max_pr_charge = "num",
    min_fr_mz = "num", max_fr_mz = "num",
    predictor = "bool", light_models = "bool", out_lib_qvalue = "num",
    export_quant = "bool", report_decoys = "bool", individual_windows = "bool",
    individual_mass_acc = "bool", global_norm = "bool", no_rt_norm = "bool",
    no_prot_norm = "bool", high_acc = "bool", no_skyline = "bool", no_stats = "bool",
    xic = "num", min_corr = "num", project_desc = "chr"
  )
}

agent_params_defaults <- function() {
  types <- agent_params_contract()
  out <- lapply(types, function(t) {
    switch(t, num = NA_real_, bool = FALSE, chr = "", chrvec = character(0), list = list())
  })
  names(out) <- names(types)
  out
}

# 旗标 -> p 字段名: mbr 是 inputId, p 里对应 reanalyse
agent_bool_param_map <- function() {
  m <- BOOL_FLAG_MAP
  m[m == "mbr"] <- "reanalyse"
  m
}

agent_params_from_command <- function(res) {
  p <- agent_params_defaults()
  bmap <- agent_bool_param_map()
  for (f in res$bool %||% character(0)) {
    key <- unname(bmap[[f]])
    if (length(key) && !is.na(key) && nzchar(key) && key %in% names(p)) p[[key]] <- TRUE
  }
  nmap <- NUM_FLAG_MAP
  for (f in names(res$num %||% list())) {
    key <- unname(nmap[[f]])
    if (length(key) && !is.na(key) && nzchar(key) && key %in% names(p)) p[[key]] <- res$num[[f]]
  }
  tmap <- TEXT_FLAG_MAP
  for (f in names(res$text %||% list())) {
    key <- unname(tmap[[f]])
    if (length(key) && !is.na(key) && nzchar(key) && key %in% names(p)) p[[key]] <- as.character(res$text[[f]])
  }
  fl <- res$files %||% list()
  p$raws <- as.character(fl$raws %||% character(0))
  p$raw_dir <- as.character(fl$raw_dir %||% "")
  p$fastas <- as.character(fl$fastas %||% character(0))
  p$lib <- if (length(fl$lib)) as.character(fl$lib[1]) else ""
  p$ref <- if (length(fl$ref)) as.character(fl$ref[1]) else ""
  p$temp <- if (length(fl$temp)) as.character(fl$temp[1]) else ""
  p$out_dir <- if (length(fl$out_dir)) as.character(fl$out_dir[1]) else ""
  p$report_name <- as.character(res$report_name %||% "")
  p$out_file <- if (nzchar(p$out_dir) && nzchar(p$report_name)) {
    file.path(p$out_dir, paste0(p$report_name, ".tsv"))
  } else ""
  p$cont_exclude <- "--cont-quant-exclude" %in% names(res$text %||% list())
  p$use_cut <- nzchar(p$cut)
  vm <- res$var_mods %||% list()
  fm <- res$fixed_mods %||% list()
  if (length(vm)) p$var_mod_rows <- lapply(vm, function(x) c(as.character(x), rep("", 3))[1:3])
  if (length(fm)) p$fixed_mod_rows <- lapply(fm, function(x) c(as.character(x), rep("", 3))[1:3])
  p
}

# 允许外发的字段 (显式白名单); 路径只发 basename
agent_public_fields <- function() {
  c("qvalue", "quant_qvalue", "protein_quant_qvalue", "matrix_qvalue",
    "threads", "mem_gb", "time_h",
    "min_pep_len", "max_pep_len", "missed_cleavages",
    "min_pr_mz", "max_pr_mz", "min_pr_charge", "max_pr_charge",
    "min_fr_mz", "max_fr_mz", "mass_acc", "mass_acc_ms1", "window", "min_peak",
    "rt_window", "im_window", "var_mods_max", "out_lib_qvalue", "xic", "min_corr",
    "met_excision", "reanalyse", "peptidoforms", "proteoforms", "matrices",
    "indiv_reports", "unimod4", "predictor", "light_models", "gen_spec_lib",
    "fasta_search", "convert_only", "use_cut", "cont_exclude", "reannotate",
    "export_quant", "report_decoys", "individual_windows", "individual_mass_acc",
    "global_norm", "no_rt_norm", "no_prot_norm", "high_acc", "no_skyline", "no_stats",
    "cut", "cont_tag", "report_name", "var_mod_rows", "fixed_mod_rows", "ver")
}

agent_params_public <- function(p, include_job_name = FALSE) {
  f <- agent_public_fields()
  out <- lapply(f, function(nm) p[[nm]])
  names(out) <- f
  out$lib_name <- if (nz_str(p$lib)) basename(as.character(p$lib)) else ""
  fastas <- as.character(p$fastas %||% character(0))
  raws <- as.character(p$raws %||% character(0))
  out$fasta_names <- utils::head(basename(fastas), 5L)
  out$n_fasta <- length(fastas)
  out$raw_names <- utils::head(basename(raws), 5L)
  out$n_raw <- length(raws)
  out$raw_dir_name <- if (nz_str(p$raw_dir)) basename(as.character(p$raw_dir)) else ""
  out$out_dir_name <- if (nz_str(p$out_dir)) basename(sub("/+$", "", as.character(p$out_dir))) else ""
  if (isTRUE(include_job_name) && nz_str(p$job_name)) out$job_name <- as.character(p$job_name)
  out
}

agent_redact_text <- function(x) {
  if (!length(x)) return(x)
  x <- gsub("/share/home/[^/]+", "~", x)
  x <- gsub("/home/[^/]+", "~", x)
  x
}

agent_log_tail <- function(path, n = 200L) {
  if (!agent_chr1(path) || !file.exists(path)) return(NULL)
  size <- file.info(path)$size
  if (is.na(size) || size == 0) return(character(0))
  lines <- tryCatch({
    if (size > 2e6) {
      system2("tail", c("-n", as.character(n), shQuote(path)), stdout = TRUE, stderr = FALSE)
    } else {
      readLines(path, warn = FALSE, encoding = "UTF-8", n = -1L)
    }
  }, error = function(e) character(0))
  utils::tail(agent_redact_text(lines), n)
}

AGENT_DOWNSTREAM_FIELDS <- c("input_rows", "proteins_final", "n_samples", "groups",
                             "species", "modules", "mode", "generated_at")

agent_snapshot_draft <- function(p, include_job_name = FALSE) {
  list(
    schema = AGENT_SNAPSHOT_SCHEMA,
    kind = "draft",
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    diann = list(params = agent_params_public(p, include_job_name = include_job_name),
                 missing = character(0)),
    results = NULL,
    downstream = NULL,
    logs = NULL,
    sources = list(params = "GUI 当前表单")
  )
}

agent_snapshot_job <- function(jobid, registry = NULL, include_job_name = FALSE) {
  reg <- registry %||% jobs_registry_load()
  if (!is.data.frame(reg) || !nrow(reg)) return(list(ok = FALSE, error = "no_registry"))
  hit <- reg[as.character(reg$jobid) == as.character(jobid), , drop = FALSE]
  if (!nrow(hit)) return(list(ok = FALSE, error = "job_not_found"))
  row <- hit[nrow(hit), , drop = FALSE]

  unavailable <- character(0)
  script <- row$script_path
  parsed <- NULL
  if (agent_chr1(script) && file.exists(script)) {
    parsed <- tryCatch(
      parse_diann_command(paste(readLines(script, warn = FALSE, encoding = "UTF-8"), collapse = intToUtf8(10))),
      error = function(e) NULL)
  }
  p <- if (is.null(parsed)) agent_params_defaults() else agent_params_from_command(parsed)
  if (is.null(parsed)) unavailable <- c(unavailable, "script_unavailable")

  p$job_name <- as.character(row[["任务名"]] %||% "")
  p$ver <- as.character(row[["版本"]] %||% "")
  p$sif <- as.character(row$sif %||% "")
  p$backend <- as.character(row$backend %||% "")
  out_dir <- as.character(row[["输出目录"]] %||% "")

  down <- NULL
  ap_file <- character(0)
  if (nzchar(out_dir) && dir.exists(out_dir)) {
    ap_file <- list.files(out_dir, pattern = "^analysis_params[.]json$",
                          recursive = TRUE, full.names = TRUE)
  }
  if (length(ap_file)) {
    j <- tryCatch(jsonlite::fromJSON(ap_file[1], simplifyVector = FALSE), error = function(e) NULL)
    if (is.list(j)) {
      down <- list(params = j[intersect(names(j), AGENT_DOWNSTREAM_FIELDS)],
                   file = basename(ap_file[1]))
    }
  }
  if (is.null(down)) unavailable <- c(unavailable, "no_downstream")

  results <- NULL
  if (!is.null(down) && is.list(down$params)) {
    results <- list(
      protein_groups = down$params$proteins_final %||% NA_integer_,
      input_rows = down$params$input_rows %||% NA_integer_,
      n_samples = down$params$n_samples %||% NA_integer_,
      source = down$file)
  }

  logp <- as.character(row[["日志"]] %||% "")
  logs <- agent_log_tail(logp, 200L)
  if (is.null(logs)) unavailable <- c(unavailable, "log_unavailable")

  defaults <- agent_params_defaults()
  missing <- names(defaults)[vapply(names(defaults), function(nm) {
    v <- p[[nm]]
    if (is.null(v) || !length(v)) return(TRUE)
    if (is.numeric(v)) return(all(is.na(v)))
    if (is.logical(v)) return(FALSE)
    all(!nzchar(as.character(v)))
  }, logical(1))]

  list(ok = TRUE, p = p, out_dir = out_dir, snapshot = list(
    schema = AGENT_SNAPSHOT_SCHEMA,
    kind = "job",
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    job = list(jobid = as.character(jobid),
               backend = as.character(row$backend %||% ""),
               version = as.character(row[["版本"]] %||% ""),
               submitted_at = as.character(row[["提交时间"]] %||% "")),
    diann = list(params = agent_params_public(p, include_job_name = include_job_name),
                 missing = missing),
    results = results,
    downstream = down,
    logs = if (is.null(logs)) NULL else list(tail = logs),
    unavailable = unique(unavailable),
    sources = list(params = "作业脚本解析", results = "analysis_params.json",
                   logs = basename(logp))
  ))
}

agent_snapshot_json <- function(snap) {
  jsonlite::toJSON(snap, auto_unbox = TRUE, null = "null", na = "null",
                   digits = NA, pretty = TRUE)
}
