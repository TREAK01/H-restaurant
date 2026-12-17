# 合家里接口联调

[2.5 业务与同步设计](../docs/04-接口设计/业务接口与同步方案.md) · [OpenAPI 3.0.3](openapi.json) · [联调验收入口](acceptance.mjs)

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

- 94 个 HTTP 操作均有成功调用样例。npm.cmd test 依次运行身份、通信、业务场景，最后核对 OpenAPI 的每个请求方法和路径模板。只有模拟服务器实际返回 2xx 才算覆盖。新增接口缺少成功样例时测试失败。
- npm.cmd start 仅开家庭端口。管理入口只由身份测试在独立的本机临时端口创建，使用每次随机生成的测试凭据。两个端口共用一份内存状态，交叉请求返回 404。普通启动不提供管理登录或签发注册码的途径。
- 模拟器从两位虚拟成员、三餐和一份白米饭配方开始，可新增或修改菜单、配方和家庭设置。支持部分查询条件，未实现完整分页。时间固定，无法验证后台跨日调度、定时撤餐、静默投递、真实设备与断电恢复。图片仅接受 photos.mjs 的测试图。恢复使用两台初始设备的固定样例，不还原真实备份。
- [身份测试](identity.test.mjs) 包含注册、换机、撤销、管理口隔离、恢复核对和照片期限。[业务场景](scenarios.test.mjs) 包含配方历史、忌口、分工、订单、特别活动、消息隔离及跨餐采购。[核心测试](contract.test.mjs) 覆盖通信结构、点餐主流程、离线、同步及图片传输。
- 模块按职责拆分。identity.mjs 处理身份与管理，members.mjs 处理个人分工与消息，catalog.mjs 处理配方，settings.mjs 处理公共设置和自定义订单，procurement.mjs 计算需求、标记和批量撤销。
- routes.mjs 定义操作，models.mjs 定义数据结构，contract.mjs 组装契约。修改后运行 npm.cmd run generate 和 npm.cmd test。生成文件受版本控制，请勿手改。mock.mjs 负责本机 HTTP、契约校验和去重，family.mjs 与 photos.mjs 处理示例状态，client.mjs 用于验证刷新与草稿决策。
- 本机明文 HTTP 仅用于联调。正式服务需按 [通信规范](../docs/04-接口设计/通信架构与接口规范.md) 和 [身份规范](../docs/04-接口设计/身份认证与设备管理.md) 独立实现 HTTPS、WSS、认证、恢复隔离和设备授权。
