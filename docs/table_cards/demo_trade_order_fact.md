# demo_trade_order_fact 表卡

## 基本信息

- **表名**：`demo_trade_order_fact`
- **用途**：支付订单事实表，用于支付订单数、支付用户数、支付金额等分析
- **粒度**：一行一笔订单
- **主时间字段**：`pay_time`
- **候选时间字段**：
  - `order_create_time`
  - `pay_time`
- **分区字段**：`ds`
- **自助开放**：是

## 常用过滤条件

- `pay_status = 'paid'`
- `is_test = 0`

## 高风险误用点

- 如果看支付指标，不能误用 `order_create_time`
- 如果看退款，不要直接拿本表当退款事实表
- 如果看支付用户数，要按 `buyer_id` 去重，不要按 `order_id` 去重

## 允许使用的字段

| 字段名 | 类型 | 含义 | 可分组 | 备注 |
|---|---|---|---|---|
| `order_id` | string | 订单 ID | 否 | 订单主键 |
| `buyer_id` | string | 买家 ID | 是 | 支付用户数按此去重 |
| `city_name` | string | 城市名称 | 是 | 公开 demo 直接放名称，避免引出真实维表编码 |
| `channel_id` | string | 渠道 ID | 是 | 可关联 `demo_channel_dim` |
| `pay_amount` | decimal(18,2) | 支付金额 | 否 | 支付金额指标用它汇总 |
| `pay_status` | string | 支付状态 | 是 | demo 里常见值为 `paid` |
| `is_test` | bigint | 是否测试单 | 是 | `0` 为否 |
| `order_create_time` | timestamp | 下单时间 | 否 | 下单口径才使用 |
| `pay_time` | timestamp | 支付时间 | 否 | 支付口径优先使用 |
| `ds` | string | 分区日期 | 是 | 形如 `yyyyMMdd` |

## 允许的 join

- 可通过 `channel_id` 关联 `demo_channel_dim`
- 可通过 `buyer_id` 关联 `demo_user_profile_dim`
- 其他 join 没有登记时，一律不能猜

## 不允许默认使用的内容

- 未在本表卡登记的字段
- 未登记的支付状态枚举
- 未登记的跨表关系
