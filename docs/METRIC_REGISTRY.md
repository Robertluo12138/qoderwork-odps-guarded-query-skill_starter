# METRIC_REGISTRY

这个文件是公开 demo 层的**指标注册表**。  
从长期维护角度看：

- **表不需要全部维护**
- **指标必须维护**

因为业务同学问的往往不是“哪张表”，而是“这个指标怎么取”。  
如果指标没有维护，Skill 就必须拒绝猜测。

---

## 维护原则

1. 指标必须登记来源表、默认时间字段、默认过滤条件和风险说明。
2. 标准指标和临时分析口径要分开维护。
3. 临时分析口径需要写明负责人和失效时间。
4. 未登记指标一律拒绝猜测。

---

## 标准指标

### 1. 支付订单数

- **指标名**：支付订单数
- **英文别名**：`paid_order_cnt`
- **来源表候选**：
  - `demo_trade_order_fact`
- **默认时间字段**：`pay_time`
- **聚合方式**：`count(distinct order_id)`
- **默认过滤条件**：
  - `pay_status = 'paid'`
  - `is_test = 0`
- **适用维度**：
  - `city_name`
  - `channel_id`
  - `ds`
- **口径风险**：
  - 不要用 `order_create_time` 代替 `pay_time`
  - 不要把退款单算成负订单数

### 2. 支付用户数

- **指标名**：支付用户数
- **英文别名**：`paid_user_cnt`
- **来源表候选**：
  - `demo_trade_order_fact`
- **默认时间字段**：`pay_time`
- **去重对象**：`buyer_id`
- **默认过滤条件**：
  - `pay_status = 'paid'`
  - `is_test = 0`
- **适用维度**：
  - `city_name`
  - `channel_id`
  - `ds`
- **口径风险**：
  - 不要按 `order_id` 去重
  - 如果用户问的是注册用户数，不能用本指标代替

### 3. 支付金额

- **指标名**：支付金额
- **英文别名**：`paid_amount`
- **来源表候选**：
  - `demo_trade_order_fact`
- **默认时间字段**：`pay_time`
- **聚合方式**：`sum(pay_amount)`
- **默认过滤条件**：
  - `pay_status = 'paid'`
  - `is_test = 0`
- **适用维度**：
  - `city_name`
  - `channel_id`
  - `ds`
- **口径风险**：
  - 不要把退款金额直接和支付金额相减，除非有单独登记的净额口径

### 4. 退款订单数

- **指标名**：退款订单数
- **英文别名**：`refund_order_cnt`
- **来源表候选**：
  - `demo_refund_order_fact`
- **默认时间字段**：`refund_time`
- **聚合方式**：`count(distinct refund_order_id)`
- **默认过滤条件**：
  - `refund_status = 'success'`
- **适用维度**：
  - `city_name`
  - `refund_reason_group`
  - `ds`
- **口径风险**：
  - 退款申请数和退款成功数不是同一个指标

### 5. 注册用户数

- **指标名**：注册用户数
- **英文别名**：`registered_user_cnt`
- **来源表候选**：
  - `demo_user_profile_dim`
- **默认时间字段**：`register_date`
- **聚合方式**：`count(distinct buyer_id)`
- **默认过滤条件**：
  - `account_status = 'active'`
- **适用维度**：
  - `user_stage`
  - `register_city_name`
  - `snapshot_ds`
- **口径风险**：
  - 快照维表要看快照日期，不要混不同 `snapshot_ds`

---

## 临时分析口径

临时分析口径不是长期标准指标，但仍然需要登记。  
如果没登记，也不能猜。

### 1. 高客单支付订单占比

- **口径名**：高客单支付订单占比
- **来源表候选**：
  - `demo_trade_order_fact`
- **默认时间字段**：`pay_time`
- **定义**：`pay_amount >= 200` 的支付订单数 / 支付订单数
- **负责人**：Demo PM
- **失效时间**：`2026-12-31`
- **风险说明**：
  - `200` 只是 demo 阈值，内部版必须填真实阈值和适用业务线

### 2. 7 日内注册后支付用户数

- **口径名**：7 日内注册后支付用户数
- **来源表候选**：
  - `demo_user_profile_dim`
  - `demo_trade_order_fact`
- **默认时间字段**：
  - 用户侧：`register_date`
  - 订单侧：`pay_time`
- **定义**：注册后 7 天内发生支付行为的去重用户数
- **负责人**：Demo Growth Analyst
- **失效时间**：`2026-10-01`
- **风险说明**：
  - 这个口径依赖跨表 join，只有在表卡中明确登记 join key 时才允许生成 SQL

---

## 对未知指标的处理

如果用户提出的指标不在这里：

1. 明确说“这个指标还没有登记”
2. 不要猜口径
3. 建议维护者先补 `METRIC_REGISTRY`
