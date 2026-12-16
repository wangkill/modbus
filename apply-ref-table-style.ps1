# ============================================================
# 参考图样式改造：卡片标题栏 + 边框表格 + 状态标签 + 图标操作列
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

# ---------- 1. 全局 CSS ----------
Write-File "ModbusPlatform.Web/wwwroot/css/site.css" @'
/* ===== 参考图风格：后台列表卡片与表格 ===== */
.ref-page {
    background: #ffffff;
    border-radius: 8px;
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.04);
    padding: 16px 20px 20px 20px;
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
    gap: 8px;
}

.ref-toolbar-title {
    font-size: 16px;
    font-weight: 600;
    color: #1f1f1f;
    margin: 0;
    display: inline-flex;
    align-items: center;
    gap: 8px;
}

.ref-title-icon {
    color: #1677ff;
    width: 18px;
    height: 18px;
    display: inline-flex;
    align-items: center;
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
    width: 180px;
    transition: border-color 0.2s;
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
}

.ref-table {
    width: 100%;
    border-collapse: collapse;
    margin: 0;
    background: #fff;
    font-size: 13.5px;
}

.ref-table thead th {
    background: #fafafa;
    color: #262626;
    font-weight: 600;
    padding: 13px 16px;
    text-align: center;
    border-bottom: 1px solid #f0f0f0;
    border-right: 1px solid #f0f0f0;
    white-space: nowrap;
    vertical-align: middle;
}
.ref-table thead th:last-child {
    border-right: none;
}

.ref-table tbody td {
    padding: 14px 16px;
    text-align: center;
    color: #333;
    border-bottom: 1px solid #f0f0f0;
    border-right: 1px solid #f0f0f0;
    vertical-align: middle;
}
.ref-table tbody td:last-child {
    border-right: none;
}
.ref-table tbody tr:last-child td {
    border-bottom: none;
}
.ref-table tbody tr:hover {
    background: #fafcff;
    transition: background 0.15s;
}

/* 状态标签：浅蓝底 + 蓝框 + 蓝字（参考图“正常”样式） */
.ref-tag {
    display: inline-block;
    padding: 2px 10px;
    font-size: 12px;
    line-height: 20px;
    border-radius: 4px;
    font-weight: 500;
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

/* 操作列图标按钮 */
.ref-actions {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 10px;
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
    transition: background 0.15s, transform 0.1s;
    text-decoration: none;
}
.ref-icon-btn:hover {
    background: #f0f5ff;
}
.ref-icon-btn.danger:hover {
    background: #fff1f0;
}
.ref-icon-btn svg {
    width: 16px;
    height: 16px;
}
.ref-icon-edit { color: #1677ff; }
.ref-icon-stop { color: #ff4d4f; }
.ref-icon-start { color: #52c41a; }
.ref-icon-delete { color: #ff4d4f; }
'@

# ---------- 2. _Host.cshtml 确保引入 site.css ----------
$hostFile = "ModbusPlatform.Web/Pages/_Host.cshtml"
if (Test-Path $hostFile) {
    $content = Get-Content $hostFile -Raw -Encoding UTF8
    if ($content -notmatch 'css/site\.css') {
        $content = $content -replace '(<link[^>]+bootstrap\.blazor\.bundle\.min\.css[^>]*>)', "`$1`r`n    <link rel=`"stylesheet`" href=`"css/site.css`" />"
        Set-Content -Path $hostFile -Value $content -Encoding UTF8
        Write-Host "_Host.cshtml 已引入 css/site.css" -ForegroundColor Green
    }
}

# ---------- 3. 重写 Services.razor（参考图主页面） ----------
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

<PageTitle>设备/服务管理</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <rect x="3" y="4" width="18" height="16" rx="2"/>
                        <line x1="3" y1="10" x2="21" y2="10"/>
                        <line x1="9" y1="10" x2="9" y2="20"/>
                    </svg>
                </span>
                设备/服务管理
            </h5>
        </div>
        <div class="ref-toolbar-right">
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
                    <th>服务名称</th>
                    <th>角色</th>
                    <th>协议/传输</th>
                    <th>端点地址</th>
                    <th>更新时间</th>
                    <th>状态</th>
                    <th style="width: 150px;">操作</th>
                </tr>
            </thead>
            <tbody>
                @if (_filtered == null || !_filtered.Any())
                {
                    <tr>
                        <td colspan="8" class="text-muted" style="padding: 32px;">暂无数据</td>
                    </tr>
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
                                        <svg class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                            <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                        </svg>
                                    </a>

                                    @if (running)
                                    {
                                        <button class="ref-icon-btn danger" title="停止" @onclick="() => StopAsync(s.Id)">
                                            <svg class="ref-icon-stop" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                <circle cx="12" cy="12" r="10"/>
                                                <line x1="4.93" y1="4.93" x2="19.07" y2="19.07"/>
                                            </svg>
                                        </button>
                                    }
                                    else
                                    {
                                        <button class="ref-icon-btn" title="启动" @onclick="() => StartAsync(s.Id)">
                                            <svg class="ref-icon-start" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                <circle cx="12" cy="12" r="10"/>
                                                <polygon points="10 8 16 12 10 16 10 8" fill="currentColor"/>
                                            </svg>
                                        </button>
                                    }

                                    <a class="ref-icon-btn" title="详情" href="@($"/services/detail/{s.Id}")">
                                        <svg class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/>
                                            <circle cx="12" cy="12" r="3"/>
                                        </svg>
                                    </a>

                                    <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteAsync(s.Id)">
                                        <svg class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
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
    private string _keyword = "";

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _services = await db.ModbusServices.OrderBy(s => s.Name).ToListAsync();
        ApplySearch();
    }

    private void ApplySearch()
    {
        if (string.IsNullOrWhiteSpace(_keyword))
        {
            _filtered = _services.ToList();
        }
        else
        {
            var kw = _keyword.Trim();
            _filtered = _services.Where(s =>
                (s.Name?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (s.Description?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (FormatEndpoint(s).Contains(kw, StringComparison.OrdinalIgnoreCase))
            ).ToList();
        }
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

# ---------- 4. 重写 Monitor.razor ----------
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
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <polyline points="22 12 18 12 15 21 9 3 6 12 2 12"/>
                    </svg>
                </span>
                实时监控
            </h5>
        </div>
        <div class="ref-toolbar-right">
            <button class="ref-btn" @onclick="ReloadMetaAsync">刷新元数据</button>
        </div>
    </div>

    <div class="ref-table-wrap">
        <table class="ref-table">
            <thead>
                <tr>
                    <th style="width: 60px;">序号</th>
                    <th>服务名称</th>
                    <th>角色</th>
                    <th>数据点</th>
                    <th>地址</th>
                    <th>类型</th>
                    <th>当前值</th>
                    <th>更新时间</th>
                    <th>状态</th>
                </tr>
            </thead>
            <tbody>
                @if (!_items.Any())
                {
                    <tr>
                        <td colspan="9" class="text-muted" style="padding: 32px;">暂无数据点</td>
                    </tr>
                }
                else
                {
                    var idx = 0;
                    foreach (var item in _items)
                    {
                        idx++;
                        <tr>
                            <td>@idx</td>
                            <td style="font-weight: 500;">@item.ServiceName</td>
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

# ---------- 5. 重写 Users.razor ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Users.razor" @'
@page "/sys/users"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.AspNetCore.Identity
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IPasswordHasher<AppUser> PasswordHasher

<PageTitle>用户管理</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/>
                        <circle cx="12" cy="7" r="4"/>
                    </svg>
                </span>
                用户管理
            </h5>
        </div>
        <div class="ref-toolbar-right">
            <input class="ref-search-input" placeholder="搜索用户名..." @bind="_keyword" @bind:event="oninput" />
            <button class="ref-btn" @onclick="ApplySearch">查询</button>
            <button class="ref-btn ref-btn-primary" @onclick="OpenCreate">+ 新增</button>
        </div>
    </div>

    <div class="ref-table-wrap">
        <table class="ref-table">
            <thead>
                <tr>
                    <th style="width: 70px;">序号</th>
                    <th>用户名</th>
                    <th>显示名</th>
                    <th>角色</th>
                    <th>状态</th>
                    <th style="width: 120px;">操作</th>
                </tr>
            </thead>
            <tbody>
                @if (!_filtered.Any())
                {
                    <tr><td colspan="6" class="text-muted" style="padding:32px;">暂无数据</td></tr>
                }
                else
                {
                    var idx = 0;
                    foreach (var row in _filtered)
                    {
                        idx++;
                        <tr>
                            <td>@idx</td>
                            <td style="font-weight: 500;">@row.UserName</td>
                            <td>@row.DisplayName</td>
                            <td>@row.RoleNames</td>
                            <td>
                                @if (row.Enabled)
                                {
                                    <span class="ref-tag ref-tag-info">正常</span>
                                }
                                else
                                {
                                    <span class="ref-tag ref-tag-default">禁用</span>
                                }
                            </td>
                            <td>
                                <div class="ref-actions">
                                    <button class="ref-icon-btn" title="编辑" @onclick="() => OpenEdit(row)">
                                        <svg class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                            <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                        </svg>
                                    </button>
                                    <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteAsync(row)">
                                        <svg class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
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

@if (_visible)
{
    <div class="modal fade show d-block" tabindex="-1" style="background-color: rgba(0,0,0,0.5);">
        <div class="modal-dialog modal-dialog-centered">
            <div class="modal-content">
                <div class="modal-header">
                    <h5 class="modal-title">@_modalTitle</h5>
                    <button type="button" class="btn-close" @onclick="CloseModal"></button>
                </div>
                <div class="modal-body">
                    <div class="mb-3">
                        <label class="form-label">用户名</label>
                        <input class="form-control" disabled="@_isEdit" @bind="_model.UserName" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">显示名</label>
                        <input class="form-control" @bind="_model.DisplayName" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">密码 @(_isEdit ? "(留空则不修改)" : "")</label>
                        <input type="password" class="form-control" @bind="_model.Password" />
                    </div>
                    <div class="form-check mb-3">
                        <input type="checkbox" class="form-check-input" id="userEnabled" @bind="_model.Enabled" />
                        <label class="form-check-label" for="userEnabled">启用</label>
                    </div>
                    <div class="mb-2">
                        <label class="form-label">角色</label>
                        @foreach (var r in _allRoles)
                        {
                            <div class="form-check">
                                <input type="checkbox" class="form-check-input"
                                       id="@($"role_{r.Id}")"
                                       checked="@_model.RoleIds.Contains(r.Id)"
                                       @onchange="e => ToggleRole(r.Id, (bool)e.Value)" />
                                <label class="form-check-label" for="@($"role_{r.Id}")">
                                    @r.Name <span class="text-muted small ms-2">@r.Description</span>
                                </label>
                            </div>
                        }
                    </div>
                </div>
                <div class="modal-footer">
                    <button class="btn btn-secondary" @onclick="CloseModal">取消</button>
                    <button class="btn btn-primary" disabled="@_saving" @onclick="SaveAsync">保存</button>
                </div>
            </div>
        </div>
    </div>
}

@code {
    private List<UserRow> _rows = new();
    private List<UserRow> _filtered = new();
    private List<AppRole> _allRoles = new();
    private string _keyword = "";
    private bool _visible = false;
    private bool _saving = false;
    private bool _isEdit = false;
    private string _modalTitle = "新建用户";
    private UserModel _model = new UserModel();
    private Guid? _editingId;

    protected override async Task OnInitializedAsync() => await LoadAsync();

    private async Task LoadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _allRoles = await db.AppRoles.OrderBy(r => r.Name).ToListAsync();
        var users = await db.AppUsers
            .Include(u => u.UserRoles).ThenInclude(ur => ur.Role)
            .OrderBy(u => u.UserName)
            .ToListAsync();

        _rows = users.Select(u => new UserRow
        {
            Id = u.Id,
            UserName = u.UserName,
            DisplayName = u.DisplayName ?? "",
            Enabled = u.Enabled,
            RoleNames = string.Join(", ", u.UserRoles.Select(ur => ur.Role.Name)),
            RoleIds = u.UserRoles.Select(ur => ur.RoleId).ToList()
        }).ToList();

        ApplySearch();
    }

    private void ApplySearch()
    {
        if (string.IsNullOrWhiteSpace(_keyword))
            _filtered = _rows.ToList();
        else
            _filtered = _rows.Where(x => x.UserName.Contains(_keyword, StringComparison.OrdinalIgnoreCase)
                                      || x.DisplayName.Contains(_keyword, StringComparison.OrdinalIgnoreCase)).ToList();
    }

    private void OpenCreate()
    {
        _isEdit = false;
        _editingId = null;
        _modalTitle = "新建用户";
        _model = new UserModel { Enabled = true, RoleIds = new List<Guid>() };
        _visible = true;
    }

    private void OpenEdit(UserRow row)
    {
        _isEdit = true;
        _editingId = row.Id;
        _modalTitle = "编辑用户";
        _model = new UserModel
        {
            UserName = row.UserName,
            DisplayName = row.DisplayName,
            Enabled = row.Enabled,
            Password = "",
            RoleIds = new List<Guid>(row.RoleIds)
        };
        _visible = true;
    }

    private void CloseModal() => _visible = false;

    private void ToggleRole(Guid roleId, bool isChecked)
    {
        if (isChecked) { if (!_model.RoleIds.Contains(roleId)) _model.RoleIds.Add(roleId); }
        else { _model.RoleIds.Remove(roleId); }
    }

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_model.UserName)) return;
        _saving = true;
        try
        {
            using var db = DbFactory.CreateDbContext();
            if (_isEdit && _editingId.HasValue)
            {
                var user = await db.AppUsers.Include(u => u.UserRoles).FirstOrDefaultAsync(u => u.Id == _editingId.Value);
                if (user == null) return;
                user.DisplayName = _model.DisplayName;
                user.Enabled = _model.Enabled;
                if (!string.IsNullOrEmpty(_model.Password))
                    user.PasswordHash = PasswordHasher.HashPassword(user, _model.Password);
                db.UserRoles.RemoveRange(user.UserRoles);
                foreach (var rid in _model.RoleIds)
                    db.UserRoles.Add(new UserRole { UserId = user.Id, RoleId = rid });
            }
            else
            {
                if (string.IsNullOrWhiteSpace(_model.Password)) return;
                var user = new AppUser
                {
                    UserName = _model.UserName,
                    DisplayName = _model.DisplayName,
                    Enabled = _model.Enabled
                };
                user.PasswordHash = PasswordHasher.HashPassword(user, _model.Password);
                db.AppUsers.Add(user);
                await db.SaveChangesAsync();
                foreach (var rid in _model.RoleIds)
                    db.UserRoles.Add(new UserRole { UserId = user.Id, RoleId = rid });
            }
            await db.SaveChangesAsync();
            _visible = false;
            await LoadAsync();
        }
        finally { _saving = false; }
    }

    private async Task DeleteAsync(UserRow row)
    {
        using var db = DbFactory.CreateDbContext();
        var user = await db.AppUsers.FirstOrDefaultAsync(u => u.Id == row.Id);
        if (user != null)
        {
            db.AppUsers.Remove(user);
            await db.SaveChangesAsync();
        }
        await LoadAsync();
    }

    public class UserRow
    {
        public Guid Id { get; set; }
        public string UserName { get; set; }
        public string DisplayName { get; set; }
        public string RoleNames { get; set; }
        public bool Enabled { get; set; }
        public List<Guid> RoleIds { get; set; }
    }

    public class UserModel
    {
        public string UserName { get; set; }
        public string DisplayName { get; set; }
        public string Password { get; set; }
        public bool Enabled { get; set; } = true;
        public List<Guid> RoleIds { get; set; } = new List<Guid>();
    }
}
'@

# ---------- 6. 构建并推送 ----------
Write-Host ">>> 清理缓存并构建..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "style(web): restyle list pages to match reference table design"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green