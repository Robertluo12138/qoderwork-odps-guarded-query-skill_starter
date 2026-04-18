# Changelog

## v0.2.1-public-demo
- 聚焦 public demo 包收口，统一版本命名、zip 文件名和文档表述
- 清理 README 中的本地绝对路径，统一主入口说明为 `docs/TABLE_INDEX.md` 与 `docs/METRIC_REGISTRY.md`
- 调整 `SKILL.md` 的私有知识说明，避免把不存在的真实 `.private.md` 文件写成引用
- 新增 `docs/ERROR_PLAYBOOK.md`，补齐运营同学最常见的错误场景说明
- 简化 `docs/INSTALL_FOR_USERS.md`，重写 `docs/PROMPT_EXAMPLES.md`，细化 `docs/SMOKE_TEST_CASES.md`
- 强化 `scripts/package_skill.py`，支持 `v0.2.1-public-demo` 这类带后缀版本，并继续排除本地缓存和运行产物
- 在 README 和部署文档中明确：周末只交付 public demo，周一公司电脑补私有知识，最终发 internal zip

## v0.2.0
- 重构为可公开托管的 QoderWork skill 样板仓库，默认只输出需求确认、SQL 草稿、自检和下一步建议
- 新增 `docs/TABLE_INDEX.md`、`docs/table_cards/`、`private_knowledge/`、`outputs/session_table_cards/` 等分层知识结构
- 将 `docs/METRIC_DICTIONARY.md` 迁移为兼容入口，新增长期维护用的 `docs/METRIC_REGISTRY.md`
- 新增 `docs/SAFE_GUARDRAILS.md`、`docs/SENSITIVE_FIELD_POLICY.md`、`templates/result_sanity_check.md`
- 增强 `SKILL.md`，明确读取优先级、候选表推荐逻辑、默认演示模式和执行门槛
- 增强 `preflight` / `run_odps` 脚本，支持 demo/prod 双模式、preview/dry-run 和审计落盘
- 新增 `scripts/package_skill.py`，支持 `public` 与 `internal` 两种打包模式
- 重写 README、部署文档、安装文档、提示词示例和冒烟测试用例

## v0.1.0
- 初始化仓库结构
- 增加第一版 `SKILL.md`
- 增加表目录、指标字典、需求清单模板
- 增加 Mac/Linux 与 Windows 的脚本骨架
- 增加部署说明和提示词示例
