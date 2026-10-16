# 三个可复现练习

## 1. 一个真实迁移

运行示例“写入 v1”，再点“读取 v2”。字号应保留，新增主题应使用迁移值。
第二次读取应显示 stored 而非 migrated。把迁移输出改为非法 JSON，旧版本应仍可读。
对应测试：testMigrationCommitsOnlyAfterSuccessfulDecode、testInvalidMigrationPreservesOldValue。

## 2. 一次回滚

先用 version=2 写入，再用 version=1 的 key 读取。记录 futureVersion，而不是覆盖默认值。
练习：设计一个只读降级策略，说明为什么不直接删除未知字段。验收：重新升级后数据未损坏。

## 3. 一次线程问题

将 observe 的队列换成后台队列。回调中读取相同 key，应正常返回。
再移除观察者，解释已经排队的回调为何仍可能执行。
练习：给一个业务观察者增加 generation，忽略页面退出后的旧回调。

真机实验：修改设置后强制退出并重启。记录观察结果，但不要由一次成功推导出抗断电保证。
