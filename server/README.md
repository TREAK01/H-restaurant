# 合家里 · 第三阶段局域网联调版

2026-12-21。服务端复用 [SQLite v1](../docs/03-数据库设计/schema-v1.sql) 和 [接口契约](../api/openapi.json)。保留仓库目录关系，单独复制 server 目录会缺少这两个文件。默认实例目录为 server/instance，开发和部署分别创建实例。本文所有命令均从仓库根目录用 PowerShell 运行。

## Windows 快速启动

使用 start.bat 时，在启动窗口按 C 复制连接资料，按 B 为新成员生成绑定码，按 R 为原成员生成换机码。B 和 R 需要管理员登录。无需先在浏览器中配置证书。绑定码也可在本机管理后台登录后从顶部生成。

优先使用免安装包 Hejiali-Server-0.9.0-win64.zip。解压后双击 Hejiali 目录中的 start.bat，按[快速启动说明](快速启动.md)完成地址和管理员设置。不要在正式和测试实例之间复制账号或凭据。启动程序不会主动改变 Windows 信任存储、防火墙、开机设置或路由器配置。若地址发生变化，程序停止并提示，不会自动替换证书。

源码版可在仓库根目录双击 [start.bat](../start.bat)。需要 Python 3.12 以上，首次联网安装到 server/.venv-start，后续依赖清单未变时跳过安装。默认数据在 server/instance，可通过 HEJIALI_HOME 指定独立目录。启动时校验数据库和证书，管理端与家庭端共用一个控制台。恢复待审核时只启动管理端。使用 Ctrl+C 停止。执行 `.\start.bat --check` 会在临时目录和随机回环端口做自检，不读取正式实例。

已用干净的 Python 3.15.2 x64 环境和 PyInstaller 6.22.3 在 Windows 构建免安装包。重建命令如下。打包程序只收集程序文件、必要资源及运行库，并在发布前运行隔离自检。产物位于 archives/windows，不纳入版本控制。

```powershell
python -m venv server/.venv-pack
server/.venv-pack/Scripts/python.exe -m pip install -r server/requirements.txt pyinstaller==6.22.3
server/.venv-pack/Scripts/python.exe -X utf8 server/package_windows.py
```

## 在开发电脑上复现测试

本次验证用 Python 3.15.2 和 Windows。先安装依赖，Flutter 和 Dart 需能在命令行运行。不要在旧笔记本直接复制开发机虚拟环境。

```powershell
python -m venv server/.venv
$python = (Resolve-Path server/.venv/Scripts/python.exe).Path
& $python -m pip install -r server/requirements.txt
& $python -X utf8 -m unittest discover -s server
Push-Location mobile
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
Pop-Location
& $python -X utf8 server/loopback.py
```

最后一条命令在临时目录创建独立家庭和测试证书，只监听回环地址的随机端口。两个 Dart 客户端通过 HTTPS 建立各自的账号和设备，经 WSS 验证任务变更，再验证按份点餐、确认菜单、采购署名和开饭。命令退出时关闭服务、清理临时目录，无需模拟器。

## 旧笔记本试部署

仅在准备联调时执行。先确认 Windows 的维护状态、Python 可用性、系统时钟、磁盘空间和网络。给运行账号设置独立私有目录，限制其他本机用户读取，尤其是数据库、备份、照片、identity.key、管理员验证文件和 TLS 密钥。不要把实例放到公开目录或同步盘。

1. 在服务器执行以下命令。根据路由器配置选择固定局域网 IP。只做电脑测试时可用 127.0.0.1，手机不能用该地址访问电脑。

```powershell
$python = (Resolve-Path server/.venv/Scripts/python.exe).Path
$lan = Read-Host '服务器局域网 IP'
& $python server/run.py init
& $python server/run.py certificates $lan
& $python server/run.py pair "https://${lan}:8443" server/instance/tls/ca.pem
```

2. 初始化时本机输入管理员名称和至少 12 位密码。证书命令只创建新目录，签发本机管理和家庭服务两张证书，有效期一年，不改动系统信任。家庭根签发私钥用后丢弃。当前版本更换 IP 或到期需要重新配对，提前安排。连接资料是第一行 JSON，第二行指纹需独立核对。只传公开连接资料，不能传密钥或备份。
3. 在两个终端分别启动服务。管理员页面只使用本机 https://127.0.0.1:8444/ 。需在专用浏览器配置中核验并信任该实例的公开 CA，不能忽略证书警告。不要给 8444 开防火墙例外，也不要通过隧道转发。仅在可信家庭局域网内按需允许手机访问 8443。

```powershell
# 终端一
server/.venv/Scripts/python.exe server/run.py admin --cert server/instance/tls/admin.pem --key server/instance/tls/admin.key

# 终端二，使用签发证书时的地址
$lan = Read-Host '服务器局域网 IP'
server/.venv/Scripts/python.exe server/run.py serve --host $lan --cert server/instance/tls/family.pem --key server/instance/tls/family.key
```

4. 本机后台为每名成员分别生成注册码，默认 15 分钟有效，明文只显示一次。手机首次打开 APP，粘贴 JSON，输入昵称和一次性码，核对指纹。换机使用原账号的换机码，不能用邀请码找回。登录后在在线页面的「我的」选择分工。正式包不包含可进入的预览模式。
5. 结束试用时在两个终端分别按 Ctrl+C。此版本没有安装系统服务、自动配置防火墙、调整休眠或开启隧道。

## 备份与恢复

家庭服务进程每分钟检查一次，默认家庭时区 03:00 自动备份，保留七天，启动时补一次最近错过的计划。后台可调整备份时刻、天数和新挂接实拍的保留月数。默认 12 个月，已过期实拍不再提供，备份中副本随批次淘汰。完整备份会复制原件，预留充足磁盘空间。同盘备份不能防止硬盘损坏。备份校验和身份识别均需要实例的 identity.key，密钥应另行妥善保管。

```powershell
& $python server/run.py backup
# 停止两个服务后再恢复，目标必须是原实例外尚不存在的目录
$batch = Read-Host '备份批次'
& $python server/run.py recover $batch server/instance-recovered
& $python server/run.py --home server/instance-recovered init
```

默认撤销所有历史登录。只在已停止并冻结可信的最后在线库、能确认其确属本家庭且完整时，才可在 recover 命令附加 --trusted-last-live。此时恢复目录处于隔离状态。用 --home server/instance-recovered 启动 admin，使用原实例的管理端证书。逐台确认保留或撤销，完成审核后才允许启动 serve。旧库必须在审核期间保持离线且路径不变。切换前重新检查账号、设备、会话和令牌摘要，过期日取较早值。审核记录留在恢复实例。原目录不会被覆盖。客户端发现恢复批次变化会停止使用旧凭据，当前联调版建议为客户端重新发换机码。

## 联合验收与已知边界

- 已在本机验证 SQLite 事务回滚、同码竞争、设备换机、两个掌勺并发确认、实拍读取权限和到期、合并采购及撤销、备份与隔离恢复。接口测试按 OpenAPI 检查已执行的主要成功响应。路由覆盖不代表全部业务组合均已验收。
- 真实设备待验收。用两部手机独立注册，核对一人 1 份、一人 1.5 份能否汇总，核对同一菜只有一个菜单、采购照片和购买人可互见。断开 Wi-Fi 后重新加入，检查旧草稿、消息刷新、换机撤销、后台恢复和服务器重启。还需在旧笔记本实际演练备份恢复。
- 在线 0.8.1 已加入食材、调味料和备注编辑、历史餐次、消息已读状态、基础设置、跨餐合并购买及按餐保存草稿。各页分别记录餐次。历史复用、离线冷启动、完整设置与在线异常恢复仍需完善。系统相册通道目前沿用预览版 JPEG 转换，服务端按接收字节保存。服务器接收 JPEG、PNG、静态 WebP，单文件上限 20 MiB、4000 万像素。HEIC 和手机原件导出待验收。
- WSS 只发送变化提示，断开后前台按 30 秒轮询并尝试重连。站内消息和加密通道登记不代表系统推送已接通。连接资料目前手动录入单个 HTTPS 入口。未开放公网、未配置 SakuraFrp、未验证 iOS。管理端页面仍需在目标电脑浏览器实测。
- 试用阶段不要存放真实敏感家庭数据。大规模历史记录分页、异常断电后的残留文件清理、长期备份空间压力、凭据轮换、管理员应急重置和完整并发验收仍需完善。
