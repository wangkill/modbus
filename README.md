# ModbusPlatform
用户名：admin
密码：Admin@123

基于 .NET 5.0 的 Modbus 服务与主站一体化管理平台，Blazor Server 后台管理界面。

## 功能

- 多 Server / 多 Master 并存，独立启停
- 传输方式可配置：TCP（Server 和 Master）、RTU（仅 Master）
- 每个 Server 可配置多个 UnitId，每个 UnitId 下挂载独立数据点
- 支持 HoldingRegister / InputRegister / Coil / DiscreteInput
- 支持 Bool / UInt16 / Int16 / UInt32 / Int32 / Float / Double
- 字节序、Scale、Offset 可配
- Master 自动轮询，断线重连
- 实时监控每 500ms 刷新
- Server 端可写入测试值便于端到端验证

## 技术栈

- .NET 5.0
- ASP.NET Core Blazor Server
- Entity Framework Core 5 + SQLite
- NModbus 3.0.81 + NModbus.Serial

## 目录结构

    ModbusPlatform.Domain/          领域实体与枚举
    ModbusPlatform.Application/     应用层接口
    ModbusPlatform.Infrastructure/  Modbus 运行时引擎与持久化
    ModbusPlatform.Web/             Blazor Server 后台

## 启动

    dotnet run --project ModbusPlatform.Web

访问 https://localhost:5001，首次启动自动创建 Demo-Server-TCP 和 Demo-Master-TCP。

## 端到端验证

1. 打开 /services，确认 Demo-Server-TCP 和 Demo-Master-TCP 均为运行中
2. 打开 /monitor，看到 Server 的 HR-100 和 Master 的 Master-HR-100 均为 0
3. 进入 Demo-Server-TCP 详情页，在 HR-100 输入 123 并点击写入
4. 回到 /monitor，两者均变为 123

## 已知限制

- Server 目前仅支持 TCP 传输；Master 支持 TCP 和 RTU
- RTU Over TCP / UDP 传输已建模但未实现运行时
- Server 写入测试仅支持 HoldingRegister 的 UInt16 / Int16
- 无用户认证与权限控制，仅供局域网内使用
- 历史数据未持久化，TagStore 仅保存在内存中
