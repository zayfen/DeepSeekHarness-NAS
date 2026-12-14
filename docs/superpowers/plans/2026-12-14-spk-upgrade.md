# SPK Upgrade Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 群晖套件升级无需手动恢复上版会话、配置、插件和端口。

**Architecture:** 在旧包仍可读时暂存，在新版启动前发布。沿用 installer 版本解析和端口向导，迁移逻辑只打入 SPK。

**Tech Stack:** DSM 7 hooks、sh、随包 Node.js、Bash 沙箱测试。

---

- [x] 在 `test/spk-upgrade-hooks.test.sh` 提取真实 hook，模拟旧版 rc.2 → rc.3 和其它残留目录。运行 `bash test/spk-upgrade-hooks.test.sh`，确认旧实现没有迁移会话。
- [x] 在 `build/spk/migrate-home.cjs` 实现准备和发布；在 `build/spk/pack-spk.sh` 接入 preupgrade、postupgrade、升级保护和按当前完整版本读取端口。验证现有 home、同版本、无数据、复制失败与重试。
- [x] 更新 `README.md`、`docs/打包规范.md`；运行 `bash test/apply-wizard-ports.test.sh` 和仓库契约测试、打包守卫，核对群晖双架构构建计划。依赖 Linux 挂载表的测试由 GitHub Actions 执行。
