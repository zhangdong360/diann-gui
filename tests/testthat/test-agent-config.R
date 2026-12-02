# agent-config: 配置读写、权限、环境变量覆盖、掩码

test_that("配置写入后可读回, 且权限为 0600", {
  skip_on_os("windows")
  path <- tempfile(fileext = ".json")
  on.exit(unlink(path), add = TRUE)
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:18080/v1"
  cfg$model <- "/home/zhangd/models/qwen3.8-27b/Qwen3.8-27B-UD-Q5_K_M.gguf"
  cfg$api_key <- "secret-key"
  diann.gui:::agent_config_write(cfg, path)
  got <- diann.gui:::agent_config_read(path)
  expect_equal(got$base_url, cfg$base_url)
  expect_equal(got$api_key, "secret-key")
  mode <- bitwAnd(as.integer(file.info(path)$mode), 511L)
  expect_equal(mode, 384L)
})

test_that("环境变量覆盖密钥与地址", {
  path <- tempfile(fileext = ".json")
  on.exit(unlink(path), add = TRUE)
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "http://127.0.0.1:1/v1"
  diann.gui:::agent_config_write(cfg, path)
  old_key <- Sys.getenv("DIANN_GUI_AI_KEY", unset = NA)
  old_url <- Sys.getenv("DIANN_GUI_AI_BASE_URL", unset = NA)
  on.exit({
    if (is.na(old_key)) Sys.unsetenv("DIANN_GUI_AI_KEY") else Sys.setenv(DIANN_GUI_AI_KEY = old_key)
    if (is.na(old_url)) Sys.unsetenv("DIANN_GUI_AI_BASE_URL") else Sys.setenv(DIANN_GUI_AI_BASE_URL = old_url)
  }, add = TRUE)
  Sys.setenv(DIANN_GUI_AI_KEY = "env-key", DIANN_GUI_AI_BASE_URL = "http://x/v1")
  got <- diann.gui:::agent_config_read(path)
  expect_equal(got$api_key, "env-key")
  expect_equal(got$base_url, "http://x/v1")
})

test_that("base_url 非法时拒绝写入", {
  path <- tempfile(fileext = ".json")
  cfg <- diann.gui:::agent_config_defaults()
  cfg$base_url <- "ftp://example.com/v1"
  expect_error(diann.gui:::agent_config_write(cfg, path), "http")
})

test_that("掩码不返回明文密钥", {
  cfg <- diann.gui:::agent_config_defaults()
  cfg$api_key <- "abcdef"
  m <- diann.gui:::agent_config_masked(cfg)
  expect_equal(m$api_key, "****")
  cfg$api_key <- ""
  expect_equal(diann.gui:::agent_config_masked(cfg)$api_key, "")
})
