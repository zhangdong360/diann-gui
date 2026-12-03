GUI_REPO_URL <- "https://github.com/zhangdong360/diann-gui"
# v1.18: 「参数速查」不再内置页面, 首页入口直接指向 DIA-NN 官方仓库 (参数文档在那里维护)
DIANN_REPO_URL <- "https://github.com/vdemichev/DiaNN"

GUI_VERSION <- sprintf("v%s.%s", utils::packageVersion("diann.gui")[1, 1], utils::packageVersion("diann.gui")[1, 2])
