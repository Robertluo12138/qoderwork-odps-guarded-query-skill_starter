# QoderWork ODPS Guarded Query Skill Starter

这是一个可公开托管的 QoderWork skill 样板仓库，目标用户是**不会写代码的运营同学**。  
它不是“万能 SQL 生成器”，而是一个**受约束的 ODPS 取数向导**：

1. 先收集需求。
2. 再读取已登记规则。
3. 然后只生成 SQL 草稿和自检。
4. 默认不自动执行。
5. 只有本地私有知识和配置都齐全时，才允许进入执行脚本。

---

## 这个仓库解决什么问题

- 公开 GitHub 仓库里不能出现真实表名、真实字段、真实项目名、真实 endpoint、真实账号信息。
- 运营同学不会写 SQL，但希望能按规则自助提需求。
- Skill 需要同时支持 macOS / Linux 和 Windows。
- Skill 必须防止 AI 猜表、猜字段、猜 join、猜指标口径。

所以这里采用了**public demo + private real knowledge** 的双层方案：

- `docs/` 放公开 demo 规则，适合周末在私人电脑上做演示和整理仓库。
- `private_knowledge/` 放周一到公司电脑后再填写的真实知识，默认被 `.gitignore` 忽略。
- `outputs/session_table_cards/` 放会话中临时补录的未知表卡，不污染公开知识库。

---

## 推荐工作流

### 周末：做 public demo 包

1. 在私人电脑维护公开仓库里的 demo 文档。
2. 保持 `DEMO_MODE=true`、`EXECUTION_ENABLED=false`。
3. 用 `python3 scripts/package_skill.py --mode public` 打出 public zip。
4. public 包只用于演示 skill 行为，不包含任何真实私有知识，也不是内部可执行版。

### 周一：做 internal 内部包

1. 在公司电脑填写 `private_knowledge/` 里的真实表索引、真实表卡、真实指标口径、真实敏感字段策略。
2. 把 `config/local.env.example` 复制为 `config/local.env`，再填本地执行配置。
3. 用 `bash scripts/preflight.sh` 或 `pwsh -File scripts/preflight.ps1` 检查环境。
4. 用 `python3 scripts/package_skill.py --mode internal` 打出 internal zip。
5. 最终发给同事的是 internal zip，而不是 public zip。

---

## 推荐目录树

```text
qoderwork-odps-guarded-query-skill-starter/
├── .gitignore
├── CHANGELOG.md
├── README.md
├── SKILL.md
├── config/
│   └── local.env.example
├── docs/
│   ├── DEPLOYMENT.md
│   ├── INSTALL_FOR_USERS.md
│   ├── METRIC_DICTIONARY.md
│   ├── METRIC_REGISTRY.md
│   ├── PROMPT_EXAMPLES.md
│   ├── REQUEST_CHECKLIST.md
│   ├── SAFE_GUARDRAILS.md
│   ├── SENSITIVE_FIELD_POLICY.md
│   ├── SMOKE_TEST_CASES.md
│   ├── TABLE_CATALOG.md
│   ├── TABLE_INDEX.md
│   └── table_cards/
├── outputs/
│   ├── audit/
│   ├── logs/
│   ├── result/
│   ├── session_table_cards/
│   └── sql/
├── private_knowledge/
│   ├── README.md
│   ├── METRIC_REGISTRY.private.template.md
│   ├── SENSITIVE_FIELD_POLICY.private.template.md
│   ├── TABLE_INDEX.private.template.md
│   └── table_cards/
├── scripts/
│   ├── package_skill.py
│   ├── preflight.ps1
│   ├── preflight.sh
│   ├── run_odps.ps1
│   └── run_odps.sh
└── templates/
    ├── requirement_card.md
    ├── result_sanity_check.md
    ├── sql_review_checklist.md
    └── table_intake_card.md
```

---

## 先读哪些文件

### 公开层

- `docs/SAFE_GUARDRAILS.md`
- `docs/SENSITIVE_FIELD_POLICY.md`
- `docs/REQUEST_CHECKLIST.md`
- `docs/TABLE_INDEX.md`
- `docs/METRIC_REGISTRY.md`
- `docs/table_cards/`
- `templates/requirement_card.md`
- `templates/sql_review_checklist.md`
- `templates/table_intake_card.md`
- `templates/result_sanity_check.md`

### 私有层

只有在公司电脑上补齐下面这些文件后，才允许进入真实执行：

- `private_knowledge/TABLE_INDEX.private.md`
- `private_knowledge/METRIC_REGISTRY.private.md`
- `private_knowledge/SENSITIVE_FIELD_POLICY.private.md`
- `private_knowledge/table_cards/*.private.md`
- `config/local.env`

---

## public 到 internal 的迁移方式

### 第一步：在 public 仓库里只保留 demo 内容

- `docs/TABLE_INDEX.md` 只放 demo 表索引。
- `docs/table_cards/` 只放少量 demo 详卡。
- `docs/METRIC_REGISTRY.md` 只放 demo 指标。
- 所有表名统一使用 `demo_*`。

### 第二步：在公司电脑补 private_knowledge

- 真实表索引写入 `private_knowledge/TABLE_INDEX.private.md`
- 真实表卡写入 `private_knowledge/table_cards/*.private.md`
- 真实指标口径写入 `private_knowledge/METRIC_REGISTRY.private.md`
- 真实敏感字段策略写入 `private_knowledge/SENSITIVE_FIELD_POLICY.private.md`

### 第三步：切到可执行模式

把 `config/local.env` 中下面两个开关改成你们的真实值：

```env
DEMO_MODE=false
EXECUTION_ENABLED=true
```

然后再跑 preflight 和 preview。只有通过检查后，才允许真实执行。

---

## 默认行为

仓库默认值是：

```env
DEMO_MODE=true
EXECUTION_ENABLED=false
```

这意味着默认只允许：

1. 提需求
2. 读规则
3. 生成 SQL 草稿
4. 做自检
5. 给出下一步建议

默认**不允许自动执行**。

---

## 主入口与兼容说明

为了避免旧文件名失效，这个版本保留了两个兼容入口：

- `docs/TABLE_CATALOG.md`
- `docs/METRIC_DICTIONARY.md`

这两个文件现在只是兼容桥接页。真正的主维护入口是：

- `docs/TABLE_INDEX.md`
- `docs/METRIC_REGISTRY.md`

旧文件名不会立刻消失，但不再建议作为主维护文件，也不应被运营同学当成主入口。

---

## 给零代码同学的最短操作路径

1. 打开仓库文件夹。
2. 按 [安装说明](docs/INSTALL_FOR_USERS.md) 的三步说明安装和使用。
3. 如果只是周末演示，直接用 public 包；如果要真实执行，先等周一在公司电脑补齐 `private_knowledge/` 和 `config/local.env`，再发 internal zip。

---

## 常用命令

### 生成 public zip

macOS / Linux:

```bash
python3 scripts/package_skill.py --mode public
```

Windows:

```powershell
py scripts/package_skill.py --mode public
```

建议的 public demo 包文件名：

```text
qoderwork-odps-guarded-query-skill-starter-v0.2.1-public-demo.zip
```

### 生成 internal zip

macOS / Linux:

```bash
python3 scripts/package_skill.py --mode internal
```

Windows:

```powershell
py scripts/package_skill.py --mode internal
```

### 环境预检

macOS / Linux:

```bash
bash scripts/preflight.sh
```

Windows:

```powershell
pwsh -File scripts/preflight.ps1
```

---

## 仓库定位

这个 starter 的重点不是“最智能”，而是：

- 规则明确
- 可公开托管
- 可内部扩展
- 默认安全
- 非技术同学也能看懂和维护

如果你需要真正的公司内部版，请以这个 public 仓库为骨架，再在公司电脑填写 `private_knowledge/` 和 `config/local.env`。
