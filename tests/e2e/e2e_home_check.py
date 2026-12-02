#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v1.17 首页 /「项目环境参数」页浏览器回归。

断言:
  (1) 默认落地页是「首页」, 且首页不含任何 Shiny 输入控件 (只读导航页)
  (2) Hero 标题/CTA、4 张环境卡、4 步流程、GitHub 图标 (href/target/rel)
  (3) 点击首页 9 个 data-nav 目标 -> 对应页签 active
  (4) 1024 宽无横向滚动
  (5) 浏览器控制台无 JS 错误 (Firefox 支持时)

用法: python3 tests/e2e/e2e_home_check.py --url http://127.0.0.1:4849/
依赖: R + 已安装当前仓库的 diann.gui, python3 + selenium, Firefox (headless)。
"""
import argparse
import time

from selenium import webdriver
from selenium.webdriver.common.by import By
from selenium.webdriver.firefox.options import Options
from selenium.webdriver.support.ui import WebDriverWait

NAV = [
    ("env", "env"),
    ("env_apptainer", "env"),
    ("env_sif", "env"),
    ("analysis", "analysis"),
    ("monitor", "monitor"),
    ("downstream", "downstream"),
    ("assistant", "assistant"),
    ("help", "help"),
    ("changelog", "changelog"),
]


def wait_until(fn, timeout, interval=0.5):
    end = time.time() + timeout
    while time.time() < end:
        try:
            if fn():
                return True
        except Exception:  # noqa: BLE001
            pass
        time.sleep(interval)
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", required=True)
    args = ap.parse_args()

    opts = Options()
    opts.add_argument("-headless")
    try:
        opts.set_capability("moz:firefoxOptions", {"log": {"level": "error"}})
    except Exception:  # noqa: BLE001
        pass
    drv = webdriver.Firefox(options=opts)
    drv.set_window_size(1680, 1200)

    failures = []

    def check(name, cond, detail=""):
        print("[%s] %s %s" % ("PASS" if cond else "FAIL", name, detail))
        if not cond:
            failures.append(name)

    def active_tab():
        # 分析页内部的 tabsetPanel 也会留下 .tab-pane.active (外层隐藏但内层仍 active),
        # 所以按可见性过滤, 取当前真正显示的那个 tab-pane
        els = drv.find_elements(By.CSS_SELECTOR, "div.tab-pane.active")
        for el in els:
            if el.is_displayed():
                return el.get_attribute("id")
        return ""

    def go_home():
        drv.execute_script("arguments[0].click();",
                           drv.find_element(By.CSS_SELECTOR, 'a[data-value="home"]'))
        wait_until(lambda: active_tab() == "shiny-tab-home", 10)

    try:
        drv.get(args.url)
        WebDriverWait(drv, 60).until(
            lambda d: d.find_element(By.ID, "shiny-tab-home").is_displayed())
        time.sleep(1)

        check("默认落地页是「首页」", active_tab() == "shiny-tab-home", active_tab())

        home_html = drv.find_element(By.ID, "shiny-tab-home").get_attribute("outerHTML")
        bad = [k for k in ("shiny-input-container", "action-button", "<select", "<input")
               if k in home_html]
        check("首页不含任何 Shiny 输入控件", not bad, ",".join(bad))
        check("Hero 标题存在", len(drv.find_elements(By.CSS_SELECTOR, ".home-hero h2")) == 1)
        n_card = len(drv.find_elements(By.CSS_SELECTOR, "#shiny-tab-home .home-card"))
        check("首页 4 张环境卡", n_card == 4, "cards=%d" % n_card)
        n_step = len(drv.find_elements(By.CSS_SELECTOR, "#shiny-tab-home .home-step"))
        check("首页 4 步流程", n_step == 4, "steps=%d" % n_step)

        gh = drv.find_element(By.CSS_SELECTOR, "a.gh-link")
        check("GitHub 图标 href 指向仓库",
              "github.com/zhangdong360/diann-gui" in (gh.get_attribute("href") or ""),
              gh.get_attribute("href"))
        check("GitHub 图标新窗口打开", gh.get_attribute("target") == "_blank",
              gh.get_attribute("target"))
        check("GitHub 图标 rel=noopener", "noopener" in (gh.get_attribute("rel") or ""),
              gh.get_attribute("rel"))

        for key, tab in NAV:
            el = drv.find_element(By.CSS_SELECTOR,
                                  '#shiny-tab-home [data-nav="%s"]' % key)
            drv.execute_script("arguments[0].click();", el)
            ok = wait_until(lambda: active_tab() == "shiny-tab-%s" % tab, 10)
            check("首页跳转 %s -> %s" % (key, tab), ok, active_tab())
            go_home()

        drv.set_window_size(1024, 800)
        go_home()
        time.sleep(0.8)
        no_hscroll = drv.execute_script(
            "return document.documentElement.scrollWidth <= window.innerWidth + 2")
        check("1024 宽无横向滚动", bool(no_hscroll))

        try:
            logs = drv.get_log("browser")
            errs = [x for x in logs if x.get("level") == "SEVERE"]
            check("浏览器控制台无 JS 错误", not errs,
                  " | ".join((x.get("message") or "")[:80] for x in errs[:2]))
        except Exception as e:  # noqa: BLE001
            print("[SKIP] 浏览器日志不可用: %s" % e)

        print("E2E-HOME %s (%d 项失败)" % ("FAIL" if failures else "PASS", len(failures)))
        return 1 if failures else 0
    finally:
        drv.quit()


if __name__ == "__main__":
    raise SystemExit(main())
