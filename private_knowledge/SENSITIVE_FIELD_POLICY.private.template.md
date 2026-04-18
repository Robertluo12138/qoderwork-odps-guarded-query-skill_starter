# SENSITIVE_FIELD_POLICY.private.md 模板

> 使用方式：把本文件复制为 `SENSITIVE_FIELD_POLICY.private.md`，再填写真实内容。

## 允许字段

- `your_safe_field`

## 禁止字段

- `your_sensitive_field`

## 维护提醒

- 允许字段和禁止字段都建议逐行用反引号包起来
- 这样 shell / PowerShell 脚本更容易解析
- 如果内部没有明确政策，宁可先收紧，不要先放开
