# ============================================================
# 为 Modbus 服务与数据点增加“数据分类”，并支持查询筛选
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

# ---------- 1. Domain 实体：ModbusService 增加 Category ----------
Write-File "ModbusPlatform.Domain/Entities/ModbusService.cs" @'
using System;
using System.Collections.Generic;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusService
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public string Name { get; set; }
        public string Category { get; set; } = "默认分类";
        public string Description { get; set; }

        public ModbusRole Role { get; set; }
        public ModbusTransportType TransportType { get; set; }
        public bool Enabled { get; set; } = true;

        public string Host { get; set; }
        public int? Port { get; set; }

        public string SerialPortName { get; set; }
        public int? BaudRate { get; set; }
        public SerialParity? Parity { get; set; }
        public int? DataBits { get; set; }
        public SerialStopBits? StopBits { get; set; }
        public int? ReadTimeoutMs { get; set; }

        public byte UnitId { get; set; } = 1;
        public int? PollingIntervalMs { get; set; }

        public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
        public DateTime? UpdatedAt { get; set; }

        public ICollection<ModbusUnit> Units { get; set; } = new List<ModbusUnit>();
        public ICollection<ModbusDataPoint> DataPoints { get; set; } = new List<ModbusDataPoint>();
    }
}
'@

# ---------- 2. Domain 实体：ModbusDataPoint 增加 Category ----------
Write-File "ModbusPlatform.Domain/Entities/ModbusDataPoint.cs" @'
using System;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusDataPoint
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public Guid ServiceId { get; set; }
        public Guid? ModbusUnitId { get; set; }

        public string Name { get; set; }
        public string Category { get; set; } = "默认分类";
        public string Description { get; set; }

        public ModbusRegisterType RegisterType { get; set; }
        public ushort Address { get; set; }
        public ushort Length { get; set; } = 1;
        public ModbusDataType DataType { get; set; } = ModbusDataType.UInt16;
        public ModbusByteOrder ByteOrder { get; set; } = ModbusByteOrder.BigEndian;

        public double Scale { get; set; } = 1.0;
        public double Offset { get; set; } = 0.0;
        public bool ReadOnly { get; set; } = false;

        public ModbusService Service { get; set; }
        public ModbusUnit Unit { get; set; }
    }
}
'@

# ---------- 3. AppDbContext 配置索引与长度 ----------
$dbContextFile = "ModbusPlatform.Infrastructure/Persistence/AppDbContext.cs"
if (Test-Path $dbContextFile) {
    $c = Get-Content $dbContextFile -Raw -Encoding UTF8

    # 为 ModbusService 增加 Category 配置
    if ($c -notmatch 'e\.Property\(x => x\.Category\)\.HasMaxLength\(100\)') {
        $c = $c -replace '(e\.Property\(x => x\.Name\)\.IsRequired\(\)\.HasMaxLength\(200\);)', @"
`$1
                e.Property(x => x.Category).HasMaxLength(100);
"@
    }

    # 为 ModbusDataPoint 增加 Category 配置
    if ($c -notmatch 'e\.Property\(x => x\.Category\)\.HasMaxLength\(100\);') {
        $c = $c -replace '(e\.Property\(x => x\.Name\)\.IsRequired\(\)\.HasMaxLength\(200\);)', @"
`$1
                e.Property(x => x.Category).HasMaxLength(100);
"@
    }

    # 如果第一次替换只替换了一处，再用更针对性的方式确保两处都有
    $serviceBlockPattern = 'modelBuilder\.Entity<ModbusService>\(e =>[\s\S]*?\}\);'
    $c = [regex]::Replace($c, $serviceBlockPattern, {
        param($m)
        $block = $m.Value
        if ($block -notmatch 'x\.Category') {
            $block = $block -replace '(e\.Property\(x => x\.Name\)\.IsRequired\(\)\.HasMaxLength\(200\);)', "`$1`r`n                e.Property(x => x.Category).HasMaxLength(100);"
        }
        return $block
    })

    $dpBlockPattern = 'modelBuilder\.Entity<ModbusDataPoint>\(e =>[\s\S]*?\}\);'
    $c = [regex]::Replace($c, $dpBlockPattern, {
        param($m)
        $block = $m.Value
        if ($block -notmatch 'x\.Category') {
            $block = $block -replace '(e\.Property\(x => x\.Name\)\.IsRequired\(\)\.HasMaxLength\(200\);)', "`$1`r`n                e.Property(x => x.Category).HasMaxLength(100);"
        }
        return $block
    })

    Set-Content -Path $dbContextFile -Value $c -Encoding UTF8
    Write-Host "AppDbContext.cs 已更新 Category 配置" -ForegroundColor Green
}

# ---------- 4. DbInitializer 种子补充分类 ----------
$initFile = "ModbusPlatform.Infrastructure/Persistence/DbInitializer.cs"
if (Test-Path $initFile) {
    $c = Get-Content $initFile -Raw -Encoding UTF8
    if ($c -notmatch 'Category\s*=') {
        $c = $c -replace '(Name\s*=\s*"Demo-Server-TCP",)', "`$1`r`n                Category = `"模拟服务`","
        $c = $c -replace '(Name\s*=\s*"HR-100",)', "`$1`r`n                Category = `"状态数据`","
        $c = $c -replace '(Name\s*=\s*"Demo-Master-TCP",)', "`$1`r`n                Category = `"模拟服务`","
        $c = $c -replace '(Name\s*=\s*"Master-HR-100",)', "`$1`r`n                Category = `"状态数据`","
        Set-Content -Path $initFile -Value $c -Encoding UTF8
        Write-Host "DbInitializer.cs 已补充分类默认值" -ForegroundColor Green
    }
}

# ---------- 5. site.css 增加下拉选择样式 ----------
$siteCss = "ModbusPlatform.Web/wwwroot/css/site.css"
if (Test-Path $siteCss) {
    $c = Get-Content $siteCss -Raw -Encoding UTF8
    if ($c -notmatch '\.ref-select') {
        $c += @'

.ref-select {
    height: 32px;
    padding: 0 8px;
    border: 1px solid #d9d9d9;
    border-radius: 6px;
    font-size: 13px;
    outline: none;
    background: #fff;
    color: #333;
    min-width: 130px;
}
.ref-select:focus {
    border-color: #1677ff;
    box-shadow: 0 0 0 2px rgba(22, 119, 255, 0.12);
}
'@
        Set-Content -Path $siteCss -Value $c -Encoding UTF8
        Write-Host "site.css 已添加 .ref-select 样式" -ForegroundColor Green
    }
}

# ---------- 6. 重写 Services.razor（增加分类列与分类筛选） ----------
Write-File "ModbusPlatform.Web/Pages/Services.razor" @'
@page "/services"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager
@inject NavigationManager Nav

<PageTitle>服务管理</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <rect x="2" y="4" width="20" height="16" rx="2"/>
                        <line x1="6" y1="8" x2="6" y2="8"/>
                        <line x1="10" y1="8" x2="10" y2="8"/>
                        <circle cx="8" cy="12" r="1"/>
                        <circle cx="12" cy="12" r="1"/>
                        <line x1="16" y1="9" x2="16" y2="15"/>
                    </svg>
                </span>
                服务管理
            </h5>
        </div>
        <div class="ref-toolbar-right">
            <select class="ref-select" @bind="_selectedCategory">
                <option value="">全部分类</option>
                @foreach (var cat in _categories)
                {
                    <option value="@cat">@cat</option>
                }
            </select>
            <input class="ref-search-input" placeholder="输入名称或端点查询..." @bind="_keyword" @bind:event="oninput" />
            <button class="ref-btn" @onclick="ApplySearch">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <polygon points="22 3 2 3 10 12.46 10 19 14 21 14 12.46 22 3"/>
                </svg>
                查询
            </button>
            <a class="ref-btn ref-btn-primary" href="/services/edit">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5">
                    <line x1="12" y1="5" x2="12" y2="19"/>
                    <line x1="5" y1="12" x2="19" y2="12"/>
                </svg>
                新增
            </a>
        </div>
    </div>

    <div class="ref-table-wrap">
        <table class="ref-table">
            <thead>
                <tr>
                    <th style="width: 70px;">序号</th>
                    <th>名称</th>
                    <th>数据分类</th>
                    <th>角色</th>
                    <th>协议/传输</th>
                    <th>端点地址</th>
                    <th>更新时间</th>
                    <th>状态</th>
                    <th style="width: 170px;">操作</th>
                </tr>
            </thead>
            <tbody>
                @if (_filtered == null || !_filtered.Any())
                {
                    <tr><td colspan="9" class="text-muted" style="padding: 32px;">暂无数据</td></tr>
                }
                else
                {
                    var index = 0;
                    foreach (var s in _filtered)
                    {
                        index++;
                        var running = RuntimeManager.IsRunning(s.Id);
                        <tr>
                            <td>@index</td>
                            <td style="font-weight: 500;">@s.Name</td>
                            <td>
                                <span class="ref-tag ref-tag-default">@(string.IsNullOrWhiteSpace(s.Category) ? "未分类" : s.Category)</span>
                            </td>
                            <td>@s.Role</td>
                            <td>Modbus @s.TransportType</td>
                            <td>@FormatEndpoint(s)</td>
                            <td>@((s.UpdatedAt ?? s.CreatedAt).ToLocalTime().ToString("yyyy-MM-dd HH:mm"))</td>
                            <td>
                                @if (running)
                                {
                                    <span class="ref-tag ref-tag-info">正常</span>
                                }
                                else
                                {
                                    <span class="ref-tag ref-tag-default">已停止</span>
                                }
                            </td>
                            <td>
                                <div class="ref-actions">
                                    <a class="ref-icon-btn" title="编辑" href="@($"/services/edit/{s.Id}")">
                                        <svg width="16" height="16" class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                            <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                        </svg>
                                    </a>

                                    @if (running)
                                    {
                                        <button class="ref-icon-btn danger" title="停止" @onclick="() => StopAsync(s.Id)">
                                            <svg width="16" height="16" class="ref-icon-stop" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                <circle cx="12" cy="12" r="10"/>
                                                <line x1="4.93" y1="4.93" x2="19.07" y2="19.07"/>
                                            </svg>
                                        </button>
                                    }
                                    else
                                    {
                                        <button class="ref-icon-btn" title="启动" @onclick="() => StartAsync(s.Id)">
                                            <svg width="16" height="16" class="ref-icon-start" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                <circle cx="12" cy="12" r="10"/>
                                                <polygon points="10 8 16 12 10 16 10 8" fill="currentColor"/>
                                            </svg>
                                        </button>
                                    }

                                    <a class="ref-icon-btn" title="详情" href="@($"/services/detail/{s.Id}")">
                                        <svg width="16" height="16" class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/>
                                            <circle cx="12" cy="12" r="3"/>
                                        </svg>
                                    </a>

                                    <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteAsync(s.Id)">
                                        <svg width="16" height="16" class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <polyline points="3 6 5 6 21 6"/>
                                            <path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>
                                            <path d="M10 11v6"/><path d="M14 11v6"/>
                                            <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/>
                                        </svg>
                                    </button>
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
    private List<ModbusService> _services = new();
    private List<ModbusService> _filtered = new();
    private List<string> _categories = new();
    private string _selectedCategory = "";
    private string _keyword = "";

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _services = await db.ModbusServices.OrderBy(s => s.Name).ToListAsync();

        _categories = _services
            .Select(s => string.IsNullOrWhiteSpace(s.Category) ? "未分类" : s.Category)
            .Distinct()
            .OrderBy(x => x)
            .ToList();

        ApplySearch();
    }

    private void ApplySearch()
    {
        IEnumerable<ModbusService> q = _services;

        if (!string.IsNullOrWhiteSpace(_selectedCategory))
        {
            q = q.Where(s =>
            {
                var cat = string.IsNullOrWhiteSpace(s.Category) ? "未分类" : s.Category;
                return cat.Equals(_selectedCategory, StringComparison.OrdinalIgnoreCase);
            });
        }

        if (!string.IsNullOrWhiteSpace(_keyword))
        {
            var kw = _keyword.Trim();
            q = q.Where(s =>
                (s.Name?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (s.Description?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (s.Category?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (FormatEndpoint(s).Contains(kw, StringComparison.OrdinalIgnoreCase))
            );
        }

        _filtered = q.ToList();
    }

    private string FormatEndpoint(ModbusService s)
    {
        if (s.TransportType == ModbusTransportType.Rtu)
            return $"{s.SerialPortName ?? "?"} @ {s.BaudRate ?? 9600}";
        return $"{s.Host ?? "0.0.0.0"}:{s.Port ?? 502}";
    }

    private async Task StartAsync(Guid id)
    {
        try { await RuntimeManager.StartAsync(id); }
        catch (Exception ex) { System.Console.WriteLine($"Start failed: {ex.Message}"); }
        StateHasChanged();
    }

    private async Task StopAsync(Guid id)
    {
        try { await RuntimeManager.StopAsync(id); }
        catch (Exception ex) { System.Console.WriteLine($"Stop failed: {ex.Message}"); }
        StateHasChanged();
    }

    private async Task DeleteAsync(Guid id)
    {
        if (RuntimeManager.IsRunning(id))
            await RuntimeManager.StopAsync(id);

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
Write-Host "Services.razor 已更新：分类列 + 分类查询" -ForegroundColor Green

# ---------- 7. ServiceEdit.razor（增加分类输入） ----------
Write-File "ModbusPlatform.Web/Pages/ServiceEdit.razor" @'
@page "/services/edit"
@page "/services/edit/{Id:guid}"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject NavigationManager Nav

<PageTitle>@(_isNew ? "新建服务" : "编辑服务")</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">@(_isNew ? "新建 Modbus 服务" : "编辑 Modbus 服务")</h5>
        </div>
        <div class="ref-toolbar-right">
            <a class="ref-btn" href="/services">返回列表</a>
        </div>
    </div>

    @if (_service == null)
    {
        <div class="text-muted py-4 text-center">加载中...</div>
    }
    else
    {
        <div class="row g-3" style="max-width: 720px;">
            <div class="col-md-6">
                <label class="form-label">名称</label>
                <input class="form-control" @bind="_service.Name" />
            </div>
            <div class="col-md-6">
                <label class="form-label">数据分类</label>
                <input class="form-control" list="serviceCategories" placeholder="如：模拟服务 / 采集设备 / 电表" @bind="_service.Category" />
                <datalist id="serviceCategories">
                    <option value="模拟服务"></option>
                    <option value="采集设备"></option>
                    <option value="电表"></option>
                    <option value="PLC"></option>
                    <option value="传感器"></option>
                </datalist>
            </div>
            <div class="col-12">
                <label class="form-label">描述</label>
                <input class="form-control" @bind="_service.Description" />
            </div>
            <div class="col-md-6">
                <label class="form-label">角色</label>
                <select class="form-select" @bind="_service.Role">
                    <option value="@ModbusRole.Server">Server（对外提供寄存器数据）</option>
                    <option value="@ModbusRole.Master">Master（主动采集外部设备）</option>
                </select>
            </div>
            <div class="col-md-6">
                <label class="form-label">传输方式</label>
                <select class="form-select" @bind="_service.TransportType">
                    <option value="@ModbusTransportType.Tcp">TCP</option>
                    @if (_service.Role == ModbusRole.Master)
                    {
                        <option value="@ModbusTransportType.Rtu">RTU（串口）</option>
                    }
                </select>
            </div>

            @if (_service.TransportType == ModbusTransportType.Rtu)
            {
                <div class="col-md-6">
                    <label class="form-label">串口</label>
                    <input class="form-control" @bind="_service.SerialPortName" placeholder="COM1" />
                </div>
                <div class="col-md-6">
                    <label class="form-label">波特率</label>
                    <input type="number" class="form-control" @bind="_service.BaudRate" />
                </div>
                <div class="col-md-4">
                    <label class="form-label">数据位</label>
                    <input type="number" class="form-control" @bind="_service.DataBits" />
                </div>
                <div class="col-md-4">
                    <label class="form-label">校验</label>
                    <select class="form-select" @bind="_service.Parity">
                        <option value="@SerialParity.None">None</option>
                        <option value="@SerialParity.Odd">Odd</option>
                        <option value="@SerialParity.Even">Even</option>
                    </select>
                </div>
                <div class="col-md-4">
                    <label class="form-label">停止位</label>
                    <select class="form-select" @bind="_service.StopBits">
                        <option value="@SerialStopBits.One">1</option>
                        <option value="@SerialStopBits.Two">2</option>
                    </select>
                </div>
            }
            else
            {
                <div class="col-md-8">
                    <label class="form-label">Host</label>
                    <input class="form-control" @bind="_service.Host" placeholder="127.0.0.1" />
                </div>
                <div class="col-md-4">
                    <label class="form-label">Port</label>
                    <input type="number" class="form-control" @bind="_service.Port" />
                </div>
            }

            <div class="col-md-6">
                <label class="form-label">站号 / UnitId</label>
                <input type="number" class="form-control" @bind="_service.UnitId" />
            </div>

            @if (_service.Role == ModbusRole.Master)
            {
                <div class="col-md-6">
                    <label class="form-label">轮询周期 (ms)</label>
                    <input type="number" class="form-control" @bind="_service.PollingIntervalMs" />
                </div>
            }

            <div class="col-12">
                <div class="form-check">
                    <input type="checkbox" class="form-check-input" id="serviceEnabled" @bind="_service.Enabled" />
                    <label class="form-check-label" for="serviceEnabled">启用（启动时自动运行）</label>
                </div>
            </div>

            <div class="col-12 mt-4">
                <button class="ref-btn ref-btn-primary" @onclick="SaveAsync">保存</button>
                <button class="ref-btn ms-2" @onclick="Cancel">取消</button>
            </div>
        </div>
    }
</div>

@code {
    [Parameter] public Guid? Id { get; set; }

    private ModbusService _service;
    private bool _isNew => !Id.HasValue;

    protected override async Task OnInitializedAsync()
    {
        using var db = DbFactory.CreateDbContext();

        if (Id.HasValue)
        {
            _service = await db.ModbusServices.FirstOrDefaultAsync(s => s.Id == Id.Value);
            if (_service == null)
            {
                Nav.NavigateTo("/services");
                return;
            }
            if (string.IsNullOrWhiteSpace(_service.Category))
                _service.Category = "默认分类";
        }
        else
        {
            _service = new ModbusService
            {
                Name = "New Service",
                Category = "默认分类",
                Role = ModbusRole.Master,
                TransportType = ModbusTransportType.Tcp,
                Host = "127.0.0.1",
                Port = 502,
                UnitId = 1,
                PollingIntervalMs = 1000,
                Enabled = true
            };
        }
    }

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_service.Category))
            _service.Category = "默认分类";

        using var db = DbFactory.CreateDbContext();
        _service.UpdatedAt = DateTime.UtcNow;

        if (Id.HasValue)
            db.ModbusServices.Update(_service);
        else
        {
            _service.CreatedAt = DateTime.UtcNow;
            db.ModbusServices.Add(_service);
        }

        await db.SaveChangesAsync();
        Nav.NavigateTo($"/services/detail/{_service.Id}");
    }

    private void Cancel() => Nav.NavigateTo("/services");
}
'@
Write-Host "ServiceEdit.razor 已更新：可编辑数据分类" -ForegroundColor Green

# ---------- 8. ServiceDetail.razor（数据分类展示 + 分类筛选 + 添加分类） ----------
Write-File "ModbusPlatform.Web/Pages/ServiceDetail.razor" @'
@page "/services/detail/{Id:guid}"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager
@inject ITagValueStore TagStore
@inject NavigationManager Nav

<PageTitle>@(_service?.Name ?? "服务详情")</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <rect x="3" y="4" width="18" height="16" rx="2"/>
                        <line x1="3" y1="10" x2="21" y2="10"/>
                        <line x1="9" y1="10" x2="9" y2="20"/>
                    </svg>
                </span>
                @(_service?.Name ?? "服务详情")
            </h5>
            @if (_service != null)
            {
                <span class="ref-tag @(_running ? "ref-tag-info" : "ref-tag-default")">
                    @(_running ? "正常" : "已停止")
                </span>
                <span class="ref-tag ref-tag-default">
                    @(string.IsNullOrWhiteSpace(_service.Category) ? "未分类" : _service.Category)
                </span>
            }
        </div>

        <div class="ref-toolbar-right">
            @if (_service != null)
            {
                @if (_running)
                {
                    <button class="ref-btn" @onclick="StopAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                            <circle cx="12" cy="12" r="10"/>
                            <line x1="8" y1="12" x2="16" y2="12"/>
                        </svg>
                        停止服务
                    </button>
                }
                else
                {
                    <button class="ref-btn" @onclick="StartAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                            <polygon points="5 3 19 12 5 21 5 3"/>
                        </svg>
                        启动服务
                    </button>
                }
                <a class="ref-btn" href="@($"/services/edit/{_service.Id}")">
                    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                        <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                    </svg>
                    编辑服务
                </a>
            }
            <a class="ref-btn" href="/services">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <line x1="19" y1="12" x2="5" y2="12"/>
                    <polyline points="12 19 5 12 12 5"/>
                </svg>
                返回列表
            </a>
        </div>
    </div>

    @if (_service == null)
    {
        <div class="text-muted py-4 text-center">加载中...</div>
    }
    else
    {
        <div class="ref-info-grid">
            <div><span class="label">角色：</span><span class="value">@_service.Role</span></div>
            <div><span class="label">数据分类：</span><span class="value">@(string.IsNullOrWhiteSpace(_service.Category) ? "未分类" : _service.Category)</span></div>
            <div><span class="label">传输方式：</span><span class="value">Modbus @_service.TransportType</span></div>
            <div><span class="label">站号(UnitId)：</span><span class="value">@_service.UnitId</span></div>
            <div><span class="label">端点：</span><span class="value">@FormatEndpoint(_service)</span></div>
        </div>

        <div class="ref-toolbar" style="margin-bottom: 10px;">
            <div class="ref-toolbar-left">
                <h6 class="mb-0 fw-semibold" style="font-size: 14px;">数据点列表</h6>
            </div>
            <div class="ref-toolbar-right">
                <select class="ref-select" @bind="_selectedCategory">
                    <option value="">全部分类</option>
                    @foreach (var cat in _categories)
                    {
                        <option value="@cat">@cat</option>
                    }
                </select>
                <input class="ref-search-input" placeholder="搜索点位名称..." @bind="_keyword" @bind:event="oninput" />
                <button class="ref-btn" @onclick="ApplyFilter">查询</button>
            </div>
        </div>

        <div class="ref-table-wrap">
            <table class="ref-table">
                <thead>
                    <tr>
                        <th style="width: 70px;">序号</th>
                        <th>名称</th>
                        <th>数据分类</th>
                        <th>寄存器类型</th>
                        <th style="width: 90px;">地址</th>
                        <th>数据类型</th>
                        <th style="width: 100px;">当前值</th>
                        <th style="width: 90px;">状态</th>
                        <th style="width: 220px;">操作</th>
                    </tr>
                </thead>
                <tbody>
                    @if (_filteredPoints == null || !_filteredPoints.Any())
                    {
                        <tr>
                            <td colspan="9" class="text-muted" style="padding: 28px;">暂无数据点，请在下方添加</td>
                        </tr>
                    }
                    else
                    {
                        var idx = 0;
                        foreach (var dp in _filteredPoints)
                        {
                            idx++;
                            <tr>
                                <td>@idx</td>
                                <td style="font-weight: 500;">@dp.Name</td>
                                <td>
                                    <span class="ref-tag ref-tag-default">@(string.IsNullOrWhiteSpace(dp.Category) ? "未分类" : dp.Category)</span>
                                </td>
                                <td>@dp.RegisterType</td>
                                <td>@dp.Address</td>
                                <td>@dp.DataType</td>
                                <td style="font-weight: 600; color: #1677ff;">@GetCurrentValue(dp)</td>
                                <td>
                                    @if (_running)
                                    {
                                        <span class="ref-tag ref-tag-info">正常</span>
                                    }
                                    else
                                    {
                                        <span class="ref-tag ref-tag-default">已停止</span>
                                    }
                                </td>
                                <td>
                                    <div class="ref-actions">
                                        @if (_service.Role == ModbusRole.Server
                                             && dp.RegisterType == ModbusRegisterType.HoldingRegister
                                             && (dp.DataType == ModbusDataType.UInt16 || dp.DataType == ModbusDataType.Int16))
                                        {
                                            <div class="ref-inline-write">
                                                <input type="number"
                                                       value="@GetWriteInput(dp.Id)"
                                                       @onchange="e => SetWriteInput(dp.Id, e.Value?.ToString())" />
                                                <button class="ref-btn ref-btn-primary"
                                                        style="height: 28px; padding: 0 8px; font-size: 12px;"
                                                        @onclick="() => WriteAsync(dp)">
                                                    <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                        <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                                        <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                                    </svg>
                                                    写入
                                                </button>
                                            </div>
                                        }
                                        <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteDataPointAsync(dp)">
                                            <svg width="16" height="16" class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                <polyline points="3 6 5 6 21 6"/>
                                                <path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>
                                                <path d="M10 11v6"/><path d="M14 11v6"/>
                                                <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/>
                                            </svg>
                                        </button>
                                    </div>
                                </td>
                            </tr>
                        }
                    }
                </tbody>
            </table>
        </div>

        <div class="ref-form-panel">
            <div class="ref-form-title">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="#1677ff" stroke-width="2">
                    <line x1="12" y1="5" x2="12" y2="19"/>
                    <line x1="5" y1="12" x2="19" y2="12"/>
                </svg>
                添加数据点
            </div>
            <div class="row g-2 align-items-center">
                <div class="col-md-2">
                    <input class="form-control form-control-sm" placeholder="名称，如 HR-101" @bind="_newDpName" />
                </div>
                <div class="col-md-2">
                    <input class="form-control form-control-sm" list="dpCategories" placeholder="数据分类" @bind="_newDpCategory" />
                    <datalist id="dpCategories">
                        <option value="状态数据"></option>
                        <option value="心跳数据"></option>
                        <option value="模拟量"></option>
                        <option value="控制量"></option>
                        <option value="默认分类"></option>
                    </datalist>
                </div>
                <div class="col-md-2">
                    <select class="form-select form-select-sm" @bind="_newDpRegisterType">
                        @foreach (ModbusRegisterType t in Enum.GetValues(typeof(ModbusRegisterType)))
                        {
                            <option value="@t">@t</option>
                        }
                    </select>
                </div>
                <div class="col-md-2">
                    <input type="number" class="form-control form-control-sm" placeholder="地址" @bind="_newDpAddress" />
                </div>
                <div class="col-md-2">
                    <select class="form-select form-select-sm" @bind="_newDpDataType">
                        @foreach (ModbusDataType t in Enum.GetValues(typeof(ModbusDataType)))
                        {
                            <option value="@t">@t</option>
                        }
                    </select>
                </div>
                <div class="col-md-2">
                    <button class="ref-btn ref-btn-primary w-100" @onclick="AddDataPointAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5">
                            <line x1="12" y1="5" x2="12" y2="19"/>
                            <line x1="5" y1="12" x2="19" y2="12"/>
                        </svg>
                        添加
                    </button>
                </div>
            </div>
        </div>
    }
</div>

@code {
    [Parameter] public Guid Id { get; set; }

    private ModbusService _service;
    private bool _running;

    private List<ModbusDataPoint> _filteredPoints = new();
    private List<string> _categories = new();
    private string _selectedCategory = "";
    private string _keyword = "";

    private string _newDpName;
    private string _newDpCategory = "默认分类";
    private ModbusRegisterType _newDpRegisterType = ModbusRegisterType.HoldingRegister;
    private ushort _newDpAddress;
    private ModbusDataType _newDpDataType = ModbusDataType.UInt16;

    private readonly Dictionary<Guid, string> _writeInputs = new Dictionary<Guid, string>();

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _service = await db.ModbusServices
            .Include(s => s.DataPoints)
            .AsSplitQuery()
            .FirstOrDefaultAsync(s => s.Id == Id);

        _running = RuntimeManager.IsRunning(Id);

        if (_service?.DataPoints != null)
        {
            _categories = _service.DataPoints
                .Select(d => string.IsNullOrWhiteSpace(d.Category) ? "未分类" : d.Category)
                .Distinct()
                .OrderBy(x => x)
                .ToList();
        }

        ApplyFilter();
    }

    private void ApplyFilter()
    {
        if (_service?.DataPoints == null)
        {
            _filteredPoints = new List<ModbusDataPoint>();
            return;
        }

        IEnumerable<ModbusDataPoint> q = _service.DataPoints;

        if (!string.IsNullOrWhiteSpace(_selectedCategory))
        {
            q = q.Where(d =>
            {
                var cat = string.IsNullOrWhiteSpace(d.Category) ? "未分类" : d.Category;
                return cat.Equals(_selectedCategory, StringComparison.OrdinalIgnoreCase);
            });
        }

        if (!string.IsNullOrWhiteSpace(_keyword))
        {
            var kw = _keyword.Trim();
            q = q.Where(d =>
                (d.Name?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (d.Category?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false));
        }

        _filteredPoints = q.OrderBy(d => d.Address).ToList();
    }

    private string FormatEndpoint(ModbusService s)
    {
        if (s.TransportType == ModbusTransportType.Rtu)
            return $"{s.SerialPortName ?? "?"} @ {s.BaudRate ?? 9600}";
        return $"{s.Host ?? "0.0.0.0"}:{s.Port ?? 502}";
    }

    private string GetCurrentValue(ModbusDataPoint dp)
    {
        if (TagStore.TryGet(dp.Id, out var v) && v != null)
            return v.ToString();
        return "(未采集)";
    }

    private string GetWriteInput(Guid dpId)
    {
        if (!_writeInputs.TryGetValue(dpId, out var v))
        {
            v = "0";
            _writeInputs[dpId] = v;
        }
        return v;
    }

    private void SetWriteInput(Guid dpId, string v)
    {
        _writeInputs[dpId] = v ?? "";
    }

    private async Task WriteAsync(ModbusDataPoint dp)
    {
        if (!ushort.TryParse(GetWriteInput(dp.Id), out var value))
            return;

        var ok = RuntimeManager.TryWriteServerHoldingRegister(Id, _service.UnitId, dp.Address, value);
        if (ok)
        {
            if (dp.DataType == ModbusDataType.UInt16)
                TagStore.Set(dp.Id, (double)value * dp.Scale + dp.Offset);
            else if (dp.DataType == ModbusDataType.Int16)
                TagStore.Set(dp.Id, (double)unchecked((short)value) * dp.Scale + dp.Offset);
        }
        else
        {
            System.Console.WriteLine("[ServiceDetail] 写入失败（服务未运行）");
        }

        await Task.CompletedTask;
        StateHasChanged();
    }

    private async Task StartAsync()
    {
        try { await RuntimeManager.StartAsync(Id); }
        catch (Exception ex) { System.Console.WriteLine($"Start failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task StopAsync()
    {
        try { await RuntimeManager.StopAsync(Id); }
        catch (Exception ex) { System.Console.WriteLine($"Stop failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task AddDataPointAsync()
    {
        if (string.IsNullOrWhiteSpace(_newDpName)) return;

        using var db = DbFactory.CreateDbContext();
        var dp = new ModbusDataPoint
        {
            ServiceId = Id,
            ModbusUnitId = null,
            Name = _newDpName,
            Category = string.IsNullOrWhiteSpace(_newDpCategory) ? "默认分类" : _newDpCategory.Trim(),
            RegisterType = _newDpRegisterType,
            Address = _newDpAddress,
            Length = 1,
            DataType = _newDpDataType,
            Scale = 1,
            Offset = 0
        };

        db.ModbusDataPoints.Add(dp);
        await db.SaveChangesAsync();

        _newDpName = null;
        _newDpAddress = 0;
        await ReloadAsync();
    }

    private async Task DeleteDataPointAsync(ModbusDataPoint dp)
    {
        using var db = DbFactory.CreateDbContext();
        var d = await db.ModbusDataPoints.FirstOrDefaultAsync(x => x.Id == dp.Id);
        if (d != null)
        {
            db.ModbusDataPoints.Remove(d);
            await db.SaveChangesAsync();
        }
        await ReloadAsync();
    }
}
'@
Write-Host "ServiceDetail.razor 已更新：数据分类列 + 分类筛选 + 添加分类" -ForegroundColor Green

# ---------- 9. Monitor.razor（增加数据分类列与分类查询条件） ----------
Write-File "ModbusPlatform.Web/Pages/Monitor.razor" @'
@page "/monitor"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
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

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <polyline points="22 12 18 12 15 21 9 3 6 12 2 12"/>
                    </svg>
                </span>
                实时监控
            </h5>
        </div>
        <div class="ref-toolbar-right">
            <select class="ref-select" @bind="_selectedCategory">
                <option value="">全部分类</option>
                @foreach (var cat in _categories)
                {
                    <option value="@cat">@cat</option>
                }
            </select>
            <input class="ref-search-input" placeholder="输入服务名或点位查询..." @bind="_keyword" @bind:event="oninput" />
            <button class="ref-btn" @onclick="ReloadMetaAsync">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <polyline points="23 4 23 10 17 10"/>
                    <path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/>
                </svg>
                刷新
            </button>
        </div>
    </div>

    <div class="ref-table-wrap">
        <table class="ref-table">
            <thead>
                <tr>
                    <th style="width: 70px;">序号</th>
                    <th>服务名称</th>
                    <th>数据分类</th>
                    <th>角色</th>
                    <th>数据点</th>
                    <th style="width: 90px;">地址</th>
                    <th>类型</th>
                    <th style="width: 140px;">当前值</th>
                    <th style="width: 140px;">更新时间</th>
                    <th style="width: 100px;">状态</th>
                </tr>
            </thead>
            <tbody>
                @if (!_filtered.Any())
                {
                    <tr><td colspan="10" class="text-muted" style="padding: 32px;">暂无数据点</td></tr>
                }
                else
                {
                    var idx = 0;
                    foreach (var item in _filtered)
                    {
                        idx++;
                        <tr>
                            <td>@idx</td>
                            <td style="font-weight: 500;">@item.ServiceName</td>
                            <td>
                                <span class="ref-tag ref-tag-default">@(string.IsNullOrWhiteSpace(item.Category) ? "未分类" : item.Category)</span>
                            </td>
                            <td>@item.Role</td>
                            <td>@item.DataPointName</td>
                            <td>@item.Address</td>
                            <td>@item.DataType</td>
                            <td style="font-weight: 600; color: #1677ff;">@item.Value</td>
                            <td>@item.Timestamp?.ToString("HH:mm:ss.fff")</td>
                            <td>
                                @if (item.IsRunning)
                                {
                                    <span class="ref-tag ref-tag-info">正常</span>
                                }
                                else
                                {
                                    <span class="ref-tag ref-tag-default">已停止</span>
                                }
                            </td>
                        </tr>
                    }
                }
            </tbody>
        </table>
    </div>
</div>

@code {
    private List<MonitorItem> _items = new();
    private List<MonitorItem> _filtered = new();
    private List<string> _categories = new();
    private string _selectedCategory = "";
    private string _keyword = "";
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
            Category = string.IsNullOrWhiteSpace(dp.Category)
                ? (string.IsNullOrWhiteSpace(s.Category) ? "未分类" : s.Category)
                : dp.Category,
            Role = s.Role,
            DataPointId = dp.Id,
            DataPointName = dp.Name,
            Address = dp.Address,
            DataType = dp.DataType,
            IsRunning = RuntimeManager.IsRunning(s.Id)
        })).ToList();

        _categories = _items
            .Select(i => i.Category)
            .Distinct()
            .OrderBy(x => x)
            .ToList();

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
        ApplyFilter();
    }

    private void ApplyFilter()
    {
        IEnumerable<MonitorItem> q = _items;

        if (!string.IsNullOrWhiteSpace(_selectedCategory))
        {
            q = q.Where(x => x.Category.Equals(_selectedCategory, StringComparison.OrdinalIgnoreCase));
        }

        if (!string.IsNullOrWhiteSpace(_keyword))
        {
            var kw = _keyword.Trim();
            q = q.Where(x =>
                (x.ServiceName?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (x.DataPointName?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (x.Category?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false)
            );
        }

        _filtered = q.ToList();
    }

    public void Dispose()
    {
        _timer?.Dispose();
    }

    public class MonitorItem
    {
        public Guid ServiceId { get; set; }
        public string ServiceName { get; set; }
        public string Category { get; set; }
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
Write-Host "Monitor.razor 已更新：分类列 + 分类筛选" -ForegroundColor Green

# ---------- 10. 清理缓存并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 11. 生成并应用 EF 迁移 ----------
Write-Host ">>> 生成数据库迁移..." -ForegroundColor Cyan
$migDir = "ModbusPlatform.Infrastructure/Migrations"
$existing = Get-ChildItem $migDir -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "AddModbusCategory" }
if ($existing) {
    Write-Host "检测到已有 AddModbusCategory 迁移，跳过 migrations add" -ForegroundColor Yellow
} else {
    dotnet ef migrations add AddModbusCategory --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web
    if ($LASTEXITCODE -ne 0) { throw "migrations add 失败" }
}

Write-Host ">>> 应用数据库迁移..." -ForegroundColor Cyan
dotnet ef database update --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web
if ($LASTEXITCODE -ne 0) { throw "database update 失败" }

# ---------- 12. 提交并推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "feat(modbus): add data category to service and datapoint with filtering support"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3