# demo_user_profile_dim 表卡

## 基本信息

- **表名**：`demo_user_profile_dim`
- **用途**：用户画像维表，用于注册用户数、用户阶段拆分、注册城市分析
- **粒度**：一行一个用户快照
- **主时间字段**：`register_date`
- **分区字段**：`snapshot_ds`
- **自助开放**：是

## 允许使用的字段

| 字段名 | 类型 | 含义 | 可分组 | 备注 |
|---|---|---|---|---|
| `buyer_id` | string | 买家 ID | 否 | 可关联订单事实表 |
| `register_date` | date | 注册日期 | 否 | 注册口径优先使用 |
| `register_city_name` | string | 注册城市 | 是 | 适合注册分析 |
| `user_stage` | string | 用户阶段 | 是 | 如新客 / 老客 / 活跃 |
| `account_status` | string | 账户状态 | 是 | demo 默认用 `active` |
| `snapshot_ds` | string | 快照分区 | 是 | 快照表必须看这个字段 |

## 允许的 join

- 可通过 `buyer_id` 与 `demo_trade_order_fact` 关联
- 如果要做注册后支付分析，必须明确时间窗口

## 风险提醒

- 快照维表不能直接替代事实表做金额统计
- 不同 `snapshot_ds` 的用户状态可能不同，不能混用
