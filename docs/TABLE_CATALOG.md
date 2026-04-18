# TABLE_CATALOG 兼容说明

这个文件名来自旧版 starter。  
从 `v0.2.1-public-demo` 开始，它明确只作为兼容桥接页保留，不再是主维护入口。

## 新的主入口

- 表轻索引：`docs/TABLE_INDEX.md`
- 少量 demo 详细表卡：`docs/table_cards/`
- 公司内部真实表索引：`private_knowledge/TABLE_INDEX.private.md`
- 公司内部真实表卡：`private_knowledge/table_cards/*.private.md`
- 会话期临时表卡：`outputs/session_table_cards/`

## 为什么改成这样

旧版 `TABLE_CATALOG.md` 把“很多表的索引信息”和“少量重点表的详细说明”写在一个文件里，长期维护会越来越重。  
新版拆成两层：

1. `TABLE_INDEX` 只维护轻量索引，适合很多表。
2. `table_cards` 只维护少量重点详卡，适合长期细化。

## 迁移建议

- 如果你之前只维护一个表目录文件，请把轻量信息迁到 `docs/TABLE_INDEX.md`
- 如果某张表要被长期自助使用，再补充到 `docs/table_cards/` 或 `private_knowledge/table_cards/`
- 不要在公开文件里填写真实表名、真实字段、真实 join 关系

一句话总结：

- **主入口是 `docs/TABLE_INDEX.md`**
- **`docs/TABLE_CATALOG.md` 只做兼容说明**
