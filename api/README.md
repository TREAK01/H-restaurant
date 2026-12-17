# 合家里接口联调

[2.5 业务与同步设计](../docs/04-接口设计/业务接口与同步方案.md) · [OpenAPI 3.0.3](openapi.json) · [联调测试](contract.test.mjs)

从仓库根目录在 PowerShell 中执行。使用 Node.js 和 npm，本次验证环境为 Node.js 26。首次安装需要访问 npm 仓库。

```powershell
Set-Location api
npm.cmd ci --ignore-scripts
npm.cmd test
npm.cmd start
```

在另一终端查看家庭餐桌、按本人版本点 1.5 份，再核对待确认的采购量。模拟数据固定为 2026 年 12 月 17 日 11 时 30 分，重启即清空。示例按空白投票运行，重复操作前重新读取 my-votes 的 version。同一次重试要复用原请求头。

```powershell
$root = 'http://127.0.0.1:8173/api/v1'
$headers = @{Authorization='Bearer guest'}
Invoke-RestMethod "$root/hall" -Headers $headers | ConvertTo-Json -Depth 8
$headers['Idempotency-Key'] = [guid]::NewGuid().ToString()
$body = '{"expected_version":0,"votes":[{"recipe_id":"rice","revision_id":"rice1","half_units":3}]}'
Invoke-RestMethod "$root/meals/lunch/my-votes" -Method Put -Headers $headers -ContentType 'application/json' -Body $body
Invoke-RestMethod "$root/items" -Headers $headers | ConvertTo-Json -Depth 6
```

预期为 112.5 g 大米，amount_scaled 为 112500。切换到 Bearer chef 模拟掌勺。两个标记仅为本地虚构身份，禁止配置真实凭据、照片或隧道。按 Ctrl+C 停止。未更改网页 Demo 的数据源。

## 覆盖边界

- 94 个 HTTP 操作，34 个标记 x-mock 为 true，表示有至少一条内存场景，非完整实现。其余家庭操作返回 501，独立后台路由在此端口返回 404。未模拟的查询参数返回 501，原图可用 variant=original。
- 模拟两位成员、当天三餐、单个按份菜谱、个人登记与投票、随心菜、菜单、开饭与取消、结束、采购标记、普通任务、消息和时段预览。列表使用固定样例，未实现完整分页、搜索、跨日调度、历史恢复、实际角色配置与投递。照片仅接受 photos.mjs 导出的测试图。模拟器不读写真实数据库。
- routes.mjs 定义操作，models.mjs 定义数据结构，contract.mjs 组装契约。修改后运行 npm.cmd run generate 和 npm.cmd test。生成文件受版本控制，请勿手改。mock.mjs 负责本机 HTTP、契约校验和去重，family.mjs 与 photos.mjs 处理示例状态，client.mjs 用于验证刷新与草稿决策。
- 本机明文 HTTP 仅用于联调。正式服务需按 [通信规范](../docs/04-接口设计/通信架构与接口规范.md) 和 [身份规范](../docs/04-接口设计/身份认证与设备管理.md) 独立实现 HTTPS、WSS、认证、恢复隔离和设备授权。
