# METRIC_DICTIONARY 兼容说明

这个文件名来自旧版 starter。  
从 `v0.2.1-public-demo` 开始，这个文件明确只作为兼容桥接页保留，主维护入口已经迁移到 `docs/METRIC_REGISTRY.md`。

## 为什么改名为 METRIC_REGISTRY

旧名字更像“概念字典”。  
新名字更强调：

- 指标是要持续维护的资产
- 指标需要登记来源表、时间字段、过滤规则和风险说明
- 未登记指标必须拒绝猜测

## 现在应该维护哪里

- 公开 demo 指标：`docs/METRIC_REGISTRY.md`
- 公司内部真实指标：`private_knowledge/METRIC_REGISTRY.private.md`

## 迁移原则

1. 表不需要全部维护，但指标必须维护。
2. 标准指标和临时分析口径要分开写。
3. 未登记指标不允许“差不多算一下”。

一句话总结：

- **主入口是 `docs/METRIC_REGISTRY.md`**
- **`docs/METRIC_DICTIONARY.md` 只做兼容说明**
