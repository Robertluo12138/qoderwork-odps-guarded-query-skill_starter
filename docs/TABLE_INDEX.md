# TABLE_INDEX

这个文件是公开 demo 层的**轻量表索引**。  
它适合维护很多表，但每张表只保留最必要的索引信息：

- 表名
- 用途
- 粒度
- 主时间字段
- 分区字段
- 风险提示
- 是否自助开放

## 维护原则

1. 公开仓库里只放 `demo_*` 示例，不放任何真实表名。
2. 很多表只需要建索引，不需要全部写详细表卡。
3. 只有高频自助表，才继续补到 `docs/table_cards/` 或 `private_knowledge/table_cards/`。
4. 如果用户只给表名，Skill 应先从这里找候选。

## demo 表索引

| 表名 | 用途 | 粒度 | 主时间字段 | 分区字段 | 风险提示 | 是否自助开放 |
|---|---|---|---|---|---|---|
| `demo_trade_order_fact` | 支付订单事实表，用于支付订单数、支付用户数、支付金额等分析 | 订单粒度 | `pay_time` | `ds` | 支付口径不能误用下单时间；退款口径不要混在本表里 | 是 |
| `demo_refund_order_fact` | 退款订单事实表，用于退款订单数、退款金额分析 | 退款单粒度 | `refund_time` | `ds` | 不能直接拿来替代支付口径；要区分申请退款与退款成功 | 是 |
| `demo_user_profile_dim` | 用户画像维表，用于补充注册日期、用户阶段等维度 | 用户粒度 | `register_date` | `snapshot_ds` | 维表字段不能当事实指标；历史快照口径要看快照日 | 是 |
| `demo_channel_dim` | 渠道维表，用于补充渠道名称、渠道组、是否自助开放 | 渠道粒度 | `effective_date` | `snapshot_ds` | 维表只能补属性，不能替代事实表计数 | 是 |
| `demo_order_item_fact` | 订单商品明细事实表，用于商品级别分析 | 订单商品行粒度 | `pay_time` | `ds` | 明细量可能很大，没有时间过滤不要直接查 | 否 |
| `demo_activity_enrollment_snapshot` | 活动报名快照表，用于活动名单和标签分析 | 用户活动快照粒度 | `snapshot_time` | `snapshot_ds` | 只适合活动名单类问题，不适合直接算支付指标 | 否 |

## 怎么配合详细表卡使用

- 如果这里只能确认候选表，但没有足够字段信息，就继续去 `docs/table_cards/` 查详细表卡。
- 如果公开层没有详细表卡，就要求用户按 `templates/table_intake_card.md` 补 schema 信息。
- 公司内部版应把真实内容填到 `private_knowledge/TABLE_INDEX.private.md`。
