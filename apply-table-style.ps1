# ============================================================
# 后台表格统一美化：带边框、表头底色、悬停高亮、按钮间距
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

function Write-File($path, $content) {
    $dir = Split-Path $path -Parent
    if ($dir -and !(Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Set-Content -Path $path -Value $content -Encoding UTF8
}

# ---------- 1. 写入自定义 CSS ----------
Write-File "ModbusPlatform.Web/wwwroot/css/site.css" @'
/* ===== 后台表格统一风格 ===== */
.modbus-card {
    background: #fff;
    border: 1px solid #dee2e6;
    border-radius: 8px;
    box-shadow: 0 1px 4px rgba(0, 0, 0, 0.06);
    overflow: hidden;
    margin-bottom: 20px;
}

.modbus-card-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 14px 18px;
    background: #f8f9fa;
    border-bottom: 1px solid #dee2e6;
}

.modbus-card-title {
    font-size: 16px;
    font-weight: 600;
    color: #303133;
    margin: 0;
}

.modbus-table {
    width: 100%;
    border-collapse: collapse;
    margin-bottom: 0 !important;
    background: #fff;
}

.modbus-table thead th {
    background-color: #f2f4f7 !important;
    color: #303133 !important;
    font-weight: 600;
    border: 1px solid #d9d9d9 !important;
    padding: 10px 12px !important;
    vertical-align: middle !important;
    white-space: nowrap;
}

.modbus-table tbody td {
    border: 1px solid #d9d9d9 !important;
    padding: 10px 12px !important;
    vertical-align: middle !important;
    color: #333;
}

.modbus-table tbody tr:nth-child(even) {
    background-color: #fafafa;
}

.modbus-table tbody tr:hover {
    background-color: #e6f4ff !important;
    transition: background-color 0.15s ease;
}

.action-buttons {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    flex-wrap: wrap;
}

.action-buttons .btn {
    margin: 0 !important;
    border-radius: 4px !important;
    white-space: nowrap;
}
'@

# ---------- 2. _Host.cshtml 引入 site.css ----------
$hostFile = "ModbusPlatform.Web/Pages/_Host.cshtml"
if (Test-Path $hostFile) {
    $content = Get-Content $hostFile -Raw -Encoding UTF8
    if ($content -notmatch 'css/site\.css') {
        $content = $content -replace '(<link[^>]+bootstrap\.blazor\.bundle\.min\.css[^>]*>)', "`$1`r`n    <link rel=`"stylesheet`" href=`"css/site.css`" />"
        Set-Content -Path $hostFile -Value $content -Encoding UTF8
        Write-Host "_Host.cshtml 已引入 css/site.css" -ForegroundColor Green
    } else {
        Write-Host "_Host.cshtml 已包含 css/site.css，跳过。" -ForegroundColor Yellow
    }
}

# ---------- 3. 重写 Services.razor ----------
Write-File "ModbusPlatform.Web/Pages/Services.razor" @'
@page "/services"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System.Linq
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager
@inject NavigationManager Nav

<PageTitle>Modbus 服务列表</PageTitle>

<h3 class="mb-3">Modbus 服务管理</h3>

<div class="modbus-card">
    <div class="modbus-card-header">
        <h5 class="modbus-card-title">服务列表</h5>
        <a class="btn btn-primary btn-sm" href="/services/edit">+ 新建服务</a>
    </div>

    <div class="table-responsive">
        <table class="table table-bordered table-hover align-middle mb-0 modbus-table">
            <thead>
                <tr>
                    <th>名称</th>
                    <th style="width: 100px;">角色</th>
                    <th style="width: 100px;">传输</th>
                    <th>端点</th>
                    <th style="width: 110px;">状态</th>
                    <th style="width: 260px;">操作</th>
                </tr>
            </thead>
            <tbody>
                @if (_services == null)
                {
                    <tr>
                        <td colspan="6" class="text-center text-muted py-4">加载中...</td>
                    </tr>
                }
                else if (!_services.Any())
                {
                    <tr>
                        <td colspan="6" class="text-center text-muted py-4">暂无服务，请点击右上角新建。</td>
                    </tr>
                }
                else
                {
                    @foreach (var s in _services)
                    {
                        var running = RuntimeManager.IsRunning(s.Id);
                        <tr>
                            <td class="fw-semibold">@s.Name</td>
                            <td>@s.Role</td>
                            <td>@s.TransportType</td>
                            <td>@FormatEndpoint(s)</td>
                            <td>
                                @if (running)
                                {
                                    <span class="badge bg-success">运行中</span>
                                }
                                else
                                {
                                    <span class="badge bg-secondary">已停止</span>
                                }
                            </td>
                            <td>
                                <div class="action-buttons">
                                    <a class="btn btn-sm btn-outline-primary" href="@($"/services/detail/{s.Id}")">详情</a>
                                    <a class="btn btn-sm btn-outline-secondary" href="@($"/services/edit/{s.Id}")">编辑</a>
                                    @if (running)
                                    {
                                        <button class="btn btn-sm btn-outline-warning" @onclick="() => StopAsync(s.Id)">停止</button>
                                    }
                                    else
                                    {
                                        <button class="btn btn-sm btn-outline-success" @onclick="() => StartAsync(s.Id)">启动</button>
                                    }
                                    <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteAsync(s.Id)">删除</button>
                                </div>
                            </td>
                        </tr>
                    }
                }
            </tbody>
        </table>
    </div>
</div>

@code {
    private List<ModbusService> _services;

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _services = await db.ModbusServices.OrderBy(s => s.Name).ToListAsync();
    }

    private string FormatEndpoint(ModbusService s)
    {
        if (s.TransportType == ModbusTransportType.Rtu)
        {
            return $"{s.SerialPortName ?? "?"} @ {s.BaudRate ?? 9600}";
        }
        return $"{s.Host ?? "0.0.0.0"}:{s.Port ?? 502}";
    }

    private async Task StartAsync(Guid id)
    {
        try
        {
            await RuntimeManager.StartAsync(id);
        }
        catch (Exception ex)
        {
            System.Console.WriteLine($"Start failed: {ex.Message}");
        }
        StateHasChanged();
    }

    private async Task StopAsync(Guid id)
    {
        try
        {
            await RuntimeManager.StopAsync(id);
        }
        catch (Exception ex)
        {
            System.Console.WriteLine($"Stop failed: {ex.Message}");
        }
        StateHasChanged();
    }

    private async Task DeleteAsync(Guid id)
    {
        if (RuntimeManager.IsRunning(id))
        {
            await RuntimeManager.StopAsync(id);
        }

        using var db = DbFactory.CreateDbContext();
        var s = await db.ModbusServices.FirstOrDefaultAsync(x => x.Id == id);
        if (s != null)
        {
            db.ModbusServices.Remove(s);
            await db.SaveChangesAsync();
        }
        await ReloadAsync();
    }
}
'@

# ---------- 4. 重写 Monitor.razor ----------
Write-File "ModbusPlatform.Web/Pages/Monitor.razor" @'
@page "/monitor"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject ITagValueStore TagStore
@inject IModbusRuntimeManager RuntimeManager
@implements IDisposable

<PageTitle>实时监控</PageTitle>

<h3 class="mb-3">实时监控</h3>

<div class="modbus-card">
    <div class="modbus-card-header">
        <h5 class="modbus-card-title">数据点实时值</h5>
        <button class="btn btn-sm btn-outline-secondary" @onclick="ReloadMetaAsync">重新加载元数据</button>
    </div>

    <div class="table-responsive">
        <table class="table table-bordered table-striped table-hover align-middle mb-0 modbus-table">
            <thead>
                <tr>
                    <th>服务</th>
                    <th style="width: 90px;">角色</th>
                    <th style="width: 100px;">运行状态</th>
                    <th>数据点</th>
                    <th style="width: 90px;">地址</th>
                    <th style="width: 110px;">类型</th>
                    <th style="width: 140px;">当前值</th>
                    <th style="width: 130px;">更新时间</th>
                </tr>
            </thead>
            <tbody>
                @if (!_items.Any())
                {
                    <tr>
                        <td colspan="8" class="text-center text-muted py-4">暂无数据点。</td>
                    </tr>
                }
                else
                {
                    @foreach (var item in _items)
                    {
                        <tr>
                            <td class="fw-semibold">@item.ServiceName</td>
                            <td>@item.Role</td>
                            <td>
                                @if (item.IsRunning)
                                {
                                    <span class="badge bg-success">运行中</span>
                                }
                                else
                                {
                                    <span class="badge bg-secondary">已停止</span>
                                }
                            </td>
                            <td>@item.DataPointName</td>
                            <td>@item.Address</td>
                            <td>@item.DataType</td>
                            <td class="fw-bold text-primary">@item.Value</td>
                            <td class="text-muted small">@item.Timestamp?.ToString("HH:mm:ss.fff")</td>
                        </tr>
                    }
                }
            </tbody>
        </table>
    </div>
</div>

@code {
    private List<MonitorItem> _items = new();
    private System.Threading.Timer _timer;

    protected override async Task OnInitializedAsync()
    {
        await ReloadMetaAsync();
        RefreshValues();

        _timer = new System.Threading.Timer(_ => InvokeAsync(() =>
        {
            RefreshValues();
            StateHasChanged();
        }), null, 500, 500);
    }

    private async Task ReloadMetaAsync()
    {
        using var db = DbFactory.CreateDbContext();
        var services = await db.ModbusServices
            .Include(s => s.DataPoints)
            .OrderBy(s => s.Name)
            .ToListAsync();

        _items = services.SelectMany(s => s.DataPoints.Select(dp => new MonitorItem
        {
            ServiceId = s.Id,
            ServiceName = s.Name,
            Role = s.Role,
            DataPointId = dp.Id,
            DataPointName = dp.Name,
            Address = dp.Address,
            DataType = dp.DataType,
            IsRunning = RuntimeManager.IsRunning(s.Id)
        })).ToList();

        RefreshValues();
    }

    private void RefreshValues()
    {
        foreach (var item in _items)
        {
            if (TagStore.TryGet(item.DataPointId, out var v) && v != null)
            {
                item.Value = v.ToString();
                item.Timestamp = DateTime.Now;
            }
            item.IsRunning = RuntimeManager.IsRunning(item.ServiceId);
        }
    }

    public void Dispose()
    {
        _timer?.Dispose();
    }

    public class MonitorItem
    {
        public Guid ServiceId { get; set; }
        public string ServiceName { get; set; }
        public ModbusRole Role { get; set; }
        public Guid DataPointId { get; set; }
        public string DataPointName { get; set; }
        public ushort Address { get; set; }
        public ModbusDataType DataType { get; set; }
        public string Value { get; set; } = "(未采集)";
        public DateTime? Timestamp { get; set; }
        public bool IsRunning { get; set; }
    }
}
'@

# ---------- 5. 重写 Users.razor（统一表格样式） ----------
$usersFile = "ModbusPlatform.Web/Pages/SysManage/Users.razor"
if (Test-Path $usersFile) {
    $c = Get-Content $usersFile -Raw -Encoding UTF8
    $c = $c -replace '<table class="table table-striped table-hover align-middle">', '<table class="table table-bordered table-striped table-hover align-middle mb-0 modbus-table">'
    $c = $c -replace '<div class="table-responsive">', '<div class="modbus-card"><div class="table-responsive">'
    $c = $c -replace '</table>\s*</div>', '</table></div></div>'
    $c = $c -replace '<button class="btn btn-sm btn-outline-primary me-1"', '<button class="btn btn-sm btn-outline-primary"'
    $c = $c -replace '(<td>\s*)<button class="btn btn-sm btn-outline-primary" @onclick="\(\) => OpenEdit\(row\)">编辑</button>\s*<button class="btn btn-sm btn-outline-danger" @onclick="\(\) => DeleteAsync\(row\)">删除</button>(\s*</td>)', "`$1<div class=`"action-buttons`"><button class=`"btn btn-sm btn-outline-primary`" @onclick=`"() => OpenEdit(row)`">编辑</button><button class=`"btn btn-sm btn-outline-danger`" @onclick=`"() => DeleteAsync(row)`">删除</button></div>`$2"
    Set-Content -Path $usersFile -Value $c -Encoding UTF8
    Write-Host "Users.razor 表格样式已更新" -ForegroundColor Green
}

# ---------- 6. 重写 Roles.razor ----------
$rolesFile = "ModbusPlatform.Web/Pages/SysManage/Roles.razor"
if (Test-Path $rolesFile) {
    $c = Get-Content $rolesFile -Raw -Encoding UTF8
    $c = $c -replace '<table class="table table-striped table-hover align-middle">', '<table class="table table-bordered table-striped table-hover align-middle mb-0 modbus-table">'
    $c = $c -replace '<div class="table-responsive">', '<div class="modbus-card"><div class="table-responsive">'
    $c = $c -replace '</table>\s*</div>', '</table></div></div>'
    $c = $c -replace '<button class="btn btn-sm btn-outline-primary me-1"', '<button class="btn btn-sm btn-outline-primary"'
    $c = $c -replace '(<td>\s*)<button class="btn btn-sm btn-outline-primary" @onclick="\(\) => OpenEdit\(row\)">编辑</button>\s*<button class="btn btn-sm btn-outline-danger" @onclick="\(\) => DeleteAsync\(row\)">删除</button>(\s*</td>)', "`$1<div class=`"action-buttons`"><button class=`"btn btn-sm btn-outline-primary`" @onclick=`"() => OpenEdit(row)`">编辑</button><button class=`"btn btn-sm btn-outline-danger`" @onclick=`"() => DeleteAsync(row)`">删除</button></div>`$2"
    Set-Content -Path $rolesFile -Value $c -Encoding UTF8
    Write-Host "Roles.razor 表格样式已更新" -ForegroundColor Green
}

# ---------- 7. 重写 Menus.razor ----------
$menusFile = "ModbusPlatform.Web/Pages/SysManage/Menus.razor"
if (Test-Path $menusFile) {
    $c = Get-Content $menusFile -Raw -Encoding UTF8
    $c = $c -replace '<table class="table table-striped table-hover align-middle">', '<table class="table table-bordered table-striped table-hover align-middle mb-0 modbus-table">'
    $c = $c -replace '<div class="table-responsive">', '<div class="modbus-card"><div class="table-responsive">'
    $c = $c -replace '</table>\s*</div>', '</table></div></div>'
    $c = $c -replace '<button class="btn btn-sm btn-outline-primary me-1"', '<button class="btn btn-sm btn-outline-primary"'
    $c = $c -replace '(<td>\s*)<button class="btn btn-sm btn-outline-primary" @onclick="\(\) => OpenEdit\(row\)">编辑</button>\s*<button class="btn btn-sm btn-outline-danger" @onclick="\(\) => DeleteAsync\(row\)">删除</button>(\s*</td>)', "`$1<div class=`"action-buttons`"><button class=`"btn btn-sm btn-outline-primary`" @onclick=`"() => OpenEdit(row)`">编辑</button><button class=`"btn btn-sm btn-outline-danger`" @onclick=`"() => DeleteAsync(row)`">删除</button></div>`$2"
    Set-Content -Path $menusFile -Value $c -Encoding UTF8
    Write-Host "Menus.razor 表格样式已更新" -ForegroundColor Green
}

# ---------- 8. 构建 ----------
Write-Host ">>> 清理缓存并构建..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 9. 提交推送 ----------
Write-Host ">>> 提交并推送到 Git..." -ForegroundColor Cyan
git add .
git commit -m "style(web): add bordered tables, card layout and action button spacing"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3