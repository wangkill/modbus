# ============================================================
# 修复 ServiceDetail 巨型 SVG + 统一数据点列表样式 + 图标按钮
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

# ---------- 1. 强制修正 _Host.cshtml，确保引入 site.css ----------
$hostFile = "ModbusPlatform.Web/Pages/_Host.cshtml"
$hostContent = @'
@page "/_Host"
@namespace ModbusPlatform.Web.Pages
@addTagHelper *, Microsoft.AspNetCore.Mvc.TagHelpers
@{
    Layout = null;
}

<!DOCTYPE html>
<html lang="zh-CN">
<head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>ModbusPlatform</title>
    <base href="~/" />
    <link rel="stylesheet" href="_content/BootstrapBlazor/css/bootstrap.blazor.bundle.min.css" />
    <link rel="stylesheet" href="css/site.css" asp-append-version="true" />
    <style>
        svg { max-width: 24px; max-height: 24px; }
    </style>
</head>
<body>
    <component type="typeof(App)" render-mode="ServerPrerendered" />

    <div id="blazor-error-ui" style="display:none; position:fixed; bottom:0; left:0; right:0; background:#ff4d4f; color:#fff; padding:12px; text-align:center; z-index:9999;">
        发生未处理错误。
        <a href="" class="reload" style="color:#fff; text-decoration:underline;">重新加载</a>
        <a class="dismiss" style="color:#fff; margin-left:12px; cursor:pointer;">✕</a>
    </div>

    <script src="_framework/blazor.server.js"></script>
    <script src="_content/BootstrapBlazor/js/bootstrap.blazor.bundle.min.js"></script>
</body>
</html>
'@
Set-Content -Path $hostFile -Value $hostContent -Encoding UTF8
Write-Host "_Host.cshtml 已强制引入 css/site.css 并限制 svg 最大尺寸" -ForegroundColor Green

# ---------- 2. 重写 site.css ----------
Write-File "ModbusPlatform.Web/wwwroot/css/site.css" @'
/* ===== 后台列表统一风格 ===== */
.ref-page {
    background: #ffffff;
    border-radius: 8px;
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.04);
    padding: 18px 20px 20px 20px;
    border: 1px solid #f0f0f0;
}

.ref-toolbar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 16px;
    gap: 12px;
    flex-wrap: wrap;
}

.ref-toolbar-left {
    display: flex;
    align-items: center;
    gap: 10px;
    flex-wrap: wrap;
}

.ref-toolbar-title {
    font-size: 16px;
    font-weight: 600;
    color: #1f1f1f;
    margin: 0;
    display: inline-flex;
    align-items: center;
    gap: 8px;
    line-height: 1.4;
}

.ref-title-icon {
    color: #1677ff;
    width: 18px;
    height: 18px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
}
.ref-title-icon svg {
    width: 18px !important;
    height: 18px !important;
    max-width: 18px !important;
    max-height: 18px !important;
    display: block;
}

.ref-toolbar-right {
    display: flex;
    align-items: center;
    gap: 8px;
    flex-wrap: wrap;
}

.ref-search-input {
    height: 32px;
    padding: 0 10px;
    border: 1px solid #d9d9d9;
    border-radius: 6px;
    font-size: 13px;
    outline: none;
    width: 190px;
    transition: border-color 0.2s;
    background: #fff;
}
.ref-search-input:focus {
    border-color: #1677ff;
    box-shadow: 0 0 0 2px rgba(22, 119, 255, 0.12);
}

.ref-btn {
    height: 32px;
    padding: 0 12px;
    border-radius: 6px;
    font-size: 13px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 6px;
    cursor: pointer;
    text-decoration: none;
    border: 1px solid #d9d9d9;
    background: #fff;
    color: #333;
    transition: all 0.2s;
    white-space: nowrap;
}
.ref-btn:hover {
    border-color: #1677ff;
    color: #1677ff;
}
.ref-btn svg {
    width: 14px !important;
    height: 14px !important;
    flex-shrink: 0;
}

.ref-btn-primary {
    background: #1677ff;
    border-color: #1677ff;
    color: #fff;
}
.ref-btn-primary:hover {
    background: #4096ff;
    border-color: #4096ff;
    color: #fff;
}

.ref-table-wrap {
    width: 100%;
    overflow-x: auto;
    border-radius: 6px;
    border: 1px solid #f0f0f0;
    background: #fff;
}

.ref-table {
    width: 100%;
    border-collapse: collapse;
    margin: 0 !important;
    background: #fff;
    font-size: 13.5px;
    table-layout: auto;
}

.ref-table thead th {
    background: #fafafa !important;
    color: #262626 !important;
    font-weight: 600;
    padding: 13px 14px !important;
    text-align: center;
    border-bottom: 1px solid #f0f0f0 !important;
    border-right: 1px solid #f0f0f0 !important;
    white-space: nowrap;
    vertical-align: middle;
}
.ref-table thead th:last-child {
    border-right: none !important;
}

.ref-table tbody td {
    padding: 12px 14px !important;
    text-align: center;
    color: #333;
    border-bottom: 1px solid #f0f0f0 !important;
    border-right: 1px solid #f0f0f0 !important;
    vertical-align: middle;
}
.ref-table tbody td:last-child {
    border-right: none !important;
}
.ref-table tbody tr:last-child td {
    border-bottom: none !important;
}
.ref-table tbody tr:hover {
    background: #fafcff !important;
    transition: background 0.15s;
}

.ref-tag {
    display: inline-block;
    padding: 2px 10px;
    font-size: 12px;
    line-height: 20px;
    border-radius: 4px;
    font-weight: 500;
    white-space: nowrap;
}
.ref-tag-info {
    color: #1677ff;
    background: #e6f4ff;
    border: 1px solid #91caff;
}
.ref-tag-success {
    color: #389e0d;
    background: #f6ffed;
    border: 1px solid #b7eb8f;
}
.ref-tag-default {
    color: #666;
    background: #f5f5f5;
    border: 1px solid #d9d9d9;
}

.ref-actions {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 8px;
    flex-wrap: nowrap;
}

.ref-icon-btn {
    background: transparent;
    border: none;
    padding: 4px;
    cursor: pointer;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    border-radius: 4px;
    transition: background 0.15s;
    text-decoration: none;
}
.ref-icon-btn:hover {
    background: #f0f5ff;
}
.ref-icon-btn.danger:hover {
    background: #fff1f0;
}
.ref-icon-btn svg {
    width: 16px !important;
    height: 16px !important;
    display: block;
}
.ref-icon-edit { color: #1677ff; }
.ref-icon-stop { color: #ff4d4f; }
.ref-icon-start { color: #52c41a; }
.ref-icon-delete { color: #ff4d4f; }

/* 详情页信息栏 */
.ref-info-grid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
    gap: 12px;
    padding: 12px 16px;
    background: #fafafa;
    border: 1px solid #f0f0f0;
    border-radius: 6px;
    margin-bottom: 18px;
    font-size: 13.5px;
}
.ref-info-grid .label {
    color: #8c8c8c;
    margin-right: 6px;
}
.ref-info-grid .value {
    color: #1f1f1f;
    font-weight: 600;
}

/* 内联写入表单 */
.ref-inline-write {
    display: inline-flex;
    align-items: center;
    gap: 6px;
}
.ref-inline-write input {
    width: 72px;
    height: 28px;
    padding: 2px 6px;
    font-size: 12px;
    border: 1px solid #d9d9d9;
    border-radius: 4px;
    text-align: center;
}

/* 添加数据点面板 */
.ref-form-panel {
    margin-top: 18px;
    padding: 16px;
    background: #fafafa;
    border: 1px solid #f0f0f0;
    border-radius: 6px;
}
.ref-form-title {
    font-size: 14px;
    font-weight: 600;
    color: #1f1f1f;
    margin-bottom: 12px;
    display: flex;
    align-items: center;
    gap: 6px;
}
'@
Write-Host "wwwroot/css/site.css 已更新" -ForegroundColor Green

# ---------- 3. 重写 ServiceDetail.razor ----------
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
            <div><span class="label">传输方式：</span><span class="value">Modbus @_service.TransportType</span></div>
            <div><span class="label">站号(UnitId)：</span><span class="value">@_service.UnitId</span></div>
            <div><span class="label">端点：</span><span class="value">@FormatEndpoint(_service)</span></div>
        </div>

        <div class="ref-toolbar" style="margin-bottom: 10px;">
            <div class="ref-toolbar-left">
                <h6 class="mb-0 fw-semibold" style="font-size: 14px;">数据点列表</h6>
            </div>
        </div>

        <div class="ref-table-wrap">
            <table class="ref-table">
                <thead>
                    <tr>
                        <th style="width: 70px;">序号</th>
                        <th>名称</th>
                        <th>寄存器类型</th>
                        <th style="width: 90px;">地址</th>
                        <th>数据类型</th>
                        <th style="width: 100px;">当前值</th>
                        <th style="width: 90px;">状态</th>
                        <th style="width: 220px;">操作</th>
                    </tr>
                </thead>
                <tbody>
                    @if (_service.DataPoints == null || !_service.DataPoints.Any())
                    {
                        <tr>
                            <td colspan="8" class="text-muted" style="padding: 28px;">暂无数据点，请在下方添加</td>
                        </tr>
                    }
                    else
                    {
                        var idx = 0;
                        foreach (var dp in _service.DataPoints.OrderBy(d => d.Address))
                        {
                            idx++;
                            <tr>
                                <td>@idx</td>
                                <td style="font-weight: 500;">@dp.Name</td>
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
                <div class="col-md-3">
                    <input class="form-control form-control-sm" placeholder="名称，如 HR-101" @bind="_newDpName" />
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
                <div class="col-md-3">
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

    private string _newDpName;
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
Write-Host "ServiceDetail.razor 已重写" -ForegroundColor Green

# ---------- 4. 给其它 razor 文件里所有 viewBox="0 0 24 24" 但没写 width 的 svg 补上宽高 ----------
Get-ChildItem -Path "ModbusPlatform.Web" -Recurse -Include "*.razor" |
    Where-Object { $_.FullName -notmatch "\\(bin|obj)\\" } |
    ForEach-Object {
        $file = $_.FullName
        $c = Get-Content $file -Raw -Encoding UTF8
        $orig = $c
        # 给没有 width 属性的 svg 补上 width="16" height="16"
        $c = $c -replace '<svg(?![^>]*\bwidth=)([^>]*)viewBox="0 0 24 24"', '<svg width="16" height="16"$1viewBox="0 0 24 24"'
        if ($c -ne $orig) {
            Set-Content -Path $file -Value $c -Encoding UTF8
            Write-Host "已补全 SVG 尺寸: $($_.Name)" -ForegroundColor Green
        }
    }

# ---------- 5. 清理并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 6. 提交推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "fix(web): fix huge svg icon, load site.css, unify ServiceDetail table and add icon buttons"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3