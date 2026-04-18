# private_knowledge 目录说明

这个目录只给公司内部版使用。  
公开 GitHub 仓库里可以保留模板和说明，但**真实内容默认被 `.gitignore` 忽略**。

---

## 什么时候填写这里

建议在公司电脑上填写，不要在私人电脑上填真实内容。

典型流程：

1. 周末在私人电脑整理公开 demo 仓库
2. 周一到公司电脑后，补齐这里的真实知识
3. 再配 `config/local.env`
4. 再打 internal zip 给同事

---

## 这里应该放什么

- `TABLE_INDEX.private.md`
- `METRIC_REGISTRY.private.md`
- `SENSITIVE_FIELD_POLICY.private.md`
- `table_cards/*.private.md`

这些文件都建议用 `.private.md` 后缀，方便 `.gitignore` 默认忽略。

---

## 推荐填写顺序

1. 先补真实表索引
2. 再补 1 到 3 张最常用的真实表卡
3. 再补真实指标口径
4. 最后补敏感字段策略和 `local.env`

---

## 不要做的事

- 不要把真实内容写回 `docs/`
- 不要把真实内容提交到公开仓库
- 不要在没有敏感字段策略时开放明细导出
