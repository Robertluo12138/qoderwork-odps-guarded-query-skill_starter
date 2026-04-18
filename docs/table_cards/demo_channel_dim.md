# demo_channel_dim 表卡

## 基本信息

- **表名**：`demo_channel_dim`
- **用途**：渠道维表，用于补充渠道名称、渠道组、自助开放标记
- **粒度**：一行一个渠道
- **主时间字段**：`effective_date`
- **分区字段**：`snapshot_ds`
- **自助开放**：是

## 允许使用的字段

| 字段名 | 类型 | 含义 | 可分组 | 备注 |
|---|---|---|---|---|
| `channel_id` | string | 渠道 ID | 否 | 维表主键 |
| `channel_name` | string | 渠道名称 | 是 | 常用展示字段 |
| `channel_group` | string | 渠道组 | 是 | 便于上卷分析 |
| `is_self_service_open` | string | 是否开放自助 | 是 | `yes` / `no` |
| `effective_date` | date | 生效日期 | 否 | 查历史版本时要注意 |
| `snapshot_ds` | string | 快照分区 | 是 | 与快照型维表配套使用 |

## 允许的 join

- 可通过 `channel_id` 被 `demo_trade_order_fact` 关联
- 不要把维表字段当成事实指标

## 风险提醒

- 维表的 `snapshot_ds` 影响历史回放结果
- 如果要看渠道趋势，仍然需要事实表提供指标
