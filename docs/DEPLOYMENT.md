# 部署与分发说明

这份文档讲的是：如何把这个公开样板仓库变成你们团队能用的内部 skill 包。

---

## 分发原则

### 公开仓库只放 demo

公开 GitHub 仓库里只能放：

- demo 表索引
- demo 表卡
- demo 指标注册表
- demo 敏感字段策略
- 跨平台脚本模板

公开仓库里**绝对不要放**：

- 真实表名
- 真实字段名
- 真实项目名
- 真实 endpoint
- 真实账号信息
- 真实指标口径

### 内部包才放真实内容

真实内容要在公司电脑上维护到：

- `private_knowledge/`
- `config/local.env`

然后再打 internal zip 给同事。

---

## 推荐流程

### 1. 周末：准备 public demo 包

1. 在私人电脑上维护公开文档。
2. 保持 `DEMO_MODE=true`、`EXECUTION_ENABLED=false`。
3. 运行 `python3 scripts/package_skill.py --mode public`。
4. 用 public zip 做演示、评审和 GitHub 托管。
5. 这个 public zip 是公开样板版，不是内部可执行版。

### 2. 周一：在公司电脑补真实知识

1. 复制 `config/local.env.example` 为 `config/local.env`
2. 填真实执行配置
3. 填写 `private_knowledge/TABLE_INDEX.private.md`
4. 填写 `private_knowledge/METRIC_REGISTRY.private.md`
5. 填写 `private_knowledge/SENSITIVE_FIELD_POLICY.private.md`
6. 补至少一张真实表卡到 `private_knowledge/table_cards/`

### 3. 做内网验证

macOS / Linux:

```bash
bash scripts/preflight.sh
bash scripts/run_odps.sh outputs/sql/demo_query.sql --preview
```

Windows:

```powershell
pwsh -File scripts/preflight.ps1
pwsh -File scripts/run_odps.ps1 -SqlFile outputs/sql/demo_query.sql -Preview
```

### 4. 生成 internal zip

macOS / Linux:

```bash
python3 scripts/package_skill.py --mode internal
```

Windows:

```powershell
py scripts/package_skill.py --mode internal
```

## Windows 极简说明

如果是 Windows 电脑：

- 预检：`pwsh -File scripts/preflight.ps1`
- 预览：`pwsh -File scripts/run_odps.ps1 -SqlFile outputs/sql/demo_query.sql -Preview`

如果 PowerShell 执行策略把脚本拦住了，请先看 `docs/ERROR_PLAYBOOK.md`，再由维护者按公司规范处理。

---

## public 和 internal 的区别

| 项目 | public | internal |
|---|---|---|
| `docs/` demo 规则 | 包含 | 包含 |
| `private_knowledge/*.private.md` | 不包含 | 包含 |
| `config/local.env` | 不包含 | 包含 |
| `outputs/` 运行产物 | 不包含 | 不包含 |
| 用途 | GitHub 公开托管、周末 demo | 公司内部实际使用 |

---

## 版本建议

### 推荐最少记 3 类变化

1. 新增了哪些表索引 / 表卡
2. 新增或调整了哪些指标口径
3. 脚本执行和安全边界改了什么

每次发 internal 包前，建议同步更新 `CHANGELOG.md`。
