# SENSITIVE_FIELD_POLICY

这个文件定义公开 demo 层的敏感字段策略示例。  
真正的公司内部策略请填写到：

- `private_knowledge/SENSITIVE_FIELD_POLICY.private.md`

---

## 维护原则

1. 公开仓库里只放泛化示例，不放真实敏感字段清单。
2. 内部版要明确哪些字段绝对禁止导出，哪些字段只允许汇总使用。
3. 未登记的敏感字段不能默认放行。

---

## Demo 允许直接出现在 SQL 中的示例字段

- `order_id`
- `city_name`
- `channel_name`
- `pay_amount`
- `pay_time`
- `ds`

这些字段只是 demo 白名单示例，表示“通常可以直接用于汇总查询或演示 SQL 草稿”。

---

## Demo 禁止直接导出的示例字段

- `phone_number`
- `id_card_no`
- `device_id`
- `full_address`
- `bank_card_no`

这些字段是 demo 黑名单示例。  
如果 SQL 命中这些字段，脚本应该阻断真实执行。

---

## 内部版建议模板

内部版建议保留这两段结构，方便脚本读取：

### 允许字段段落

- 逐行写成 `- \`field_name\``

### 禁止字段段落

- 逐行写成 `- \`field_name\``

这样做的好处是 shell / PowerShell 脚本都容易解析。
