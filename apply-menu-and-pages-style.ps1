# ============================================================
# 1. 左侧菜单栏优化：一级/二级区分 + 图标 + 折叠高亮
# 2. 服务管理 / 实时监控 / 用户管理 统一为菜单管理样式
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

# ---------- 1. 追加侧边栏样式到 site.css ----------
$siteCss = "ModbusPlatform.Web/wwwroot/css/site.css"
$existingCss = ""
if (Test-Path $siteCss) {
    $existingCss = Get-Content $siteCss -Raw -Encoding UTF8
}

$sidebarCss = @'

/* ===== 左侧导航菜单 ===== */
.sidebar-menu {
    width: 220px;
    min-height: 100vh;
    background: #001529;
    color: #fff;
    display: flex;
    flex-direction: column;
    flex-shrink: 0;
    user-select: none;
}

.sidebar-brand {
    height: 56px;
    display: flex;
    align-items: center;
    padding: 0 20px;
    font-size: 17px;
    font-weight: 600;
    color: #fff;
    border-bottom: 1px solid rgba(255,255,255,0.08);
    gap: 10px;
    letter-spacing: 0.5px;
}

.sidebar-brand-icon {
    width: 22px;
    height: 22px;
    color: #1677ff;
    display: inline-flex;
    align-items: center;
    justify-content: center;
}

.sidebar-nav {
    padding: 10px 0;
    flex: 1;
    overflow-y: auto;
}

.menu-group {
    margin: 3px 10px;
}

.menu-item {
    display: flex;
    align-items: center;
    height: 42px;
    padding: 0 12px;
    border-radius: 6px;
    color: rgba(255,255,255,0.82);
    text-decoration: none;
    font-size: 14px;
    cursor: pointer;
    transition: all 0.2s;
    gap: 10px;
}

.menu-item:hover {
    background: rgba(255,255,255,0.08);
    color: #fff;
}

.menu-item.active {
    background: #1677ff;
    color: #fff;
    font-weight: 500;
    box-shadow: 0 2px 8px rgba(22,119,255,0.38);
}

.menu-icon {
    width: 18px;
    height: 18px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
    opacity: 0.92;
}
.menu-icon svg {
    width: 17px !important;
    height: 17px !important;
    display: block;
}

.menu-title {
    flex: 1;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
}

.menu-arrow {
    width: 14px;
    height: 14px;
    transition: transform 0.22s ease;
    opacity: 0.65;
    display: inline-flex;
    align-items: center;
    justify-content: center;
}
.menu-arrow svg {
    width: 12px !important;
    height: 12px !important;
}
.menu-arrow.open {
    transform: rotate(90deg);
    opacity: 1;
}

.submenu-list {
    margin-top: 4px;
    margin-bottom: 6px;
    padding-left: 14px;
    position: relative;
}

.submenu-list::before {
    content: "";
    position: absolute;
    left: 20px;
    top: 4px;
    bottom: 4px;
    width: 1px;
    background: rgba(255,255,255,0.14);
}

.submenu-item {
    display: flex;
    align-items: center;
    height: 36px;
    padding: 0 10px 0 22px;
    margin: 3px 0;
    border-radius: 6px;
    color: rgba(255,255,255,0.7);
    text-decoration: none;
    font-size: 13px;
    transition: all 0.18s;
    gap: 8px;
}

.submenu-item:hover {
    background: rgba(255,255,255,0.08);
    color: #fff;
}

.submenu-item.active {
    background: rgba(22,119,255,0.28);
    color: #fff;
    font-weight: 500;
    box-shadow: inset 2px 0 0 #1677ff;
}

.submenu-icon {
    width: 15px;
    height: 15px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
    opacity: 0.85;
}
.submenu-icon svg {
    width: 14px !important;
    height: 14px !important;
    display: block;
}
'@

if ($existingCss -notmatch '\.sidebar-menu') {
    Set-Content -Path $siteCss -Value ($existingCss + $sidebarCss) -Encoding UTF8
    Write-Host "site.css 已追加侧边栏菜单样式" -ForegroundColor Green
} else {
    # 替换旧侧边栏样式块（保留前面内容）
    $idx = $existingCss.IndexOf('/* ===== 左侧导航菜单 ===== */')
    if ($idx -ge 0) {
        $newCss = $existingCss.Substring(0, $idx) + $sidebarCss
        Set-Content -Path $siteCss -Value $newCss -Encoding UTF8
        Write-Host "site.css 已更新侧边栏菜单样式" -ForegroundColor Green
    }
}

# ---------- 2. 重写 NavMenu.razor ----------
Write-File "ModbusPlatform.Web/Shared/NavMenu.razor" @'
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Security.Claims
@using System.Threading.Tasks
@using Microsoft.AspNetCore.Components.Authorization
@using Microsoft.AspNetCore.Components.Routing
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Domain.Entities
@inject IMenuService MenuService
@inject NavigationManager Nav
@implements IDisposable

<aside class="sidebar-menu">
    <div class="sidebar-brand">
        <span class="sidebar-brand-icon">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                <rect x="2" y="3" width="20" height="14" rx="2"/>
                <line x1="8" y1="21" x2="16" y2="21"/>
                <line x1="12" y1="17" x2="12" y2="21"/>
            </svg>
        </span>
        Modbus 平台
    </div>

    <nav class="sidebar-nav">
        @foreach (var menu in _menus)
        {
            var hasChildren = menu.Children != null && menu.Children.Any();
            var isExpanded = _expanded.Contains(menu.Id) || (hasChildren && menu.Children.Any(c => IsActive(c.Path)));
            var parentActive = !hasChildren && IsActive(menu.Path);

            if (hasChildren)
            {
                <div class="menu-group">
                    <div class="menu-item @(isExpanded ? "active-parent" : "")"
                         @onclick="() => ToggleExpand(menu.Id)">
                        <span class="menu-icon">
                            @RenderIcon(menu.Icon, 17)
                        </span>
                        <span class="menu-title">@menu.Name</span>
                        <span class="menu-arrow @(isExpanded ? "open" : "")">
                            <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5">
                                <polyline points="9 18 15 12 9 6"/>
                            </svg>
                        </span>
                    </div>

                    @if (isExpanded)
                    {
                        <div class="submenu-list">
                            @foreach (var child in menu.Children)
                            {
                                var childActive = IsActive(child.Path);
                                <a href="@child.Path" class="submenu-item @(childActive ? "active" : "")">
                                    <span class="submenu-icon">
                                        @RenderIcon(child.Icon, 14)
                                    </span>
                                    <span>@child.Name</span>
                                </a>
                            }
                        </div>
                    }
                </div>
            }
            else
            {
                <div class="menu-group">
                    <a href="@menu.Path" class="menu-item @(parentActive ? "active" : "")">
                        <span class="menu-icon">
                            @RenderIcon(menu.Icon, 17)
                        </span>
                        <span class="menu-title">@menu.Name</span>
                    </a>
                </div>
            }
        }
    </nav>
</aside>

@code {
    private List<AppMenu> _menus = new();
    private HashSet<Guid> _expanded = new();
    private string _currentPath = "/";

    [CascadingParameter] private Task<AuthenticationState> AuthenticationStateTask { get; set; }

    protected override async Task OnInitializedAsync()
    {
        Nav.LocationChanged += OnLocationChanged;
        UpdateCurrentPath();

        try
        {
            var authState = await AuthenticationStateTask;
            var userIdStr = authState.User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (Guid.TryParse(userIdStr, out var userId))
            {
                _menus = await MenuService.GetMenusForUserAsync(userId);
                // 默认展开包含子菜单的一级菜单
                foreach (var m in _menus.Where(x => x.Children != null && x.Children.Any()))
                    _expanded.Add(m.Id);
            }
        }
        catch (Exception ex)
        {
            System.Console.WriteLine($"[NavMenu] load failed: {ex.Message}");
        }
    }

    private void ToggleExpand(Guid id)
    {
        if (_expanded.Contains(id))
            _expanded.Remove(id);
        else
            _expanded.Add(id);
    }

    private void OnLocationChanged(object sender, LocationChangedEventArgs e)
    {
        UpdateCurrentPath();
        InvokeAsync(StateHasChanged);
    }

    private void UpdateCurrentPath()
    {
        var rel = Nav.ToBaseRelativePath(Nav.Uri);
        if (string.IsNullOrEmpty(rel))
            _currentPath = "/";
        else
            _currentPath = "/" + rel.Split('?')[0].Trim('/');
    }

    private bool IsActive(string path)
    {
        if (string.IsNullOrWhiteSpace(path)) return false;
        if (path == "/") return _currentPath == "/";
        var p = "/" + path.Trim('/');
        return _currentPath.Equals(p, StringComparison.OrdinalIgnoreCase)
            || _currentPath.StartsWith(p + "/", StringComparison.OrdinalIgnoreCase);
    }

    private RenderFragment RenderIcon(string iconName, int size) => __builder =>
    {
        var key = (iconName ?? "").Trim().ToLowerInvariant();
        switch (key)
        {
            case "dashboard":
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"><rect x=\"3\" y=\"3\" width=\"7\" height=\"7\"/><rect x=\"14\" y=\"3\" width=\"7\" height=\"7\"/><rect x=\"14\" y=\"14\" width=\"7\" height=\"7\"/><rect x=\"3\" y=\"14\" width=\"7\" height=\"7\"/></svg>");
                break;
            case "api":
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"><rect x=\"2\" y=\"4\" width=\"20\" height=\"16\" rx=\"2\"/><line x1=\"6\" y1=\"8\" x2=\"6\" y2=\"8\"/><line x1=\"10\" y1=\"8\" x2=\"10\" y2=\"8\"/><circle cx=\"8\" cy=\"12\" r=\"1\"/><circle cx=\"12\" cy=\"12\" r=\"1\"/><line x1=\"16\" y1=\"9\" x2=\"16\" y2=\"15\"/></svg>");
                break;
            case "monitor":
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"><polyline points=\"22 12 18 12 15 21 9 3 6 12 2 12\"/></svg>");
                break;
            case "setting":
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"><circle cx=\"12\" cy=\"12\" r=\"3\"/><path d=\"M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.01a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51h.01a1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.01a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z\"/></svg>");
                break;
            case "user":
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"><path d=\"M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2\"/><circle cx=\"12\" cy=\"7\" r=\"4\"/></svg>");
                break;
            case "team":
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"><path d=\"M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z\"/></svg>");
                break;
            case "menu":
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"><line x1=\"8\" y1=\"6\" x2=\"21\" y2=\"6\"/><line x1=\"8\" y1=\"12\" x2=\"21\" y2=\"12\"/><line x1=\"8\" y1=\"18\" x2=\"21\" y2=\"18\"/><circle cx=\"4\" cy=\"6\" r=\"1\"/><circle cx=\"4\" cy=\"12\" r=\"1\"/><circle cx=\"4\" cy=\"18\" r=\"1\"/></svg>");
                break;
            default:
                __builder.AddMarkupContent(0, $"<svg width=\"{size}\" height=\"{size}\" viewBox=\"0 0 24 24\" fill=\"currentColor\"><circle cx=\"12\" cy=\"12\" r=\"4\"/></svg>");
                break;
        }
    };

    public void Dispose()
    {
        Nav.LocationChanged -= OnLocationChanged;
    }
}
'@
Write-Host "NavMenu.razor 已重写" -ForegroundColor Green

# ---------- 3. 重写 Services.razor（与菜单管理统一样式） ----------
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
                    <tr><td colspan="8" class="text-muted" style="padding: 32px;">暂无数据</td></tr>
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
Write-Host "Services.razor 已重写" -ForegroundColor Green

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
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <polyline points="22 12 18 12 15 21 9 3 6 12 2 12"/>
                    </svg>
                </span>
                实时监控
            </h5>
        </div>
        <div class="ref-toolbar-right">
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
                    <tr><td colspan="9" class="text-muted" style="padding: 32px;">暂无数据点</td></tr>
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
            Role = s.Role,
            DataPointId = dp.Id,
            DataPointName = dp.Name,
            Address = dp.Address,
            DataType = dp.DataType,
            IsRunning = RuntimeManager.IsRunning(s.Id)
        })).ToList();

        RefreshValues();
        ApplySearch();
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
        ApplySearch();
    }

    private void ApplySearch()
    {
        if (string.IsNullOrWhiteSpace(_keyword))
            _filtered = _items.ToList();
        else
        {
            var kw = _keyword.Trim();
            _filtered = _items.Where(x =>
                (x.ServiceName?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (x.DataPointName?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false)
            ).ToList();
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
Write-Host "Monitor.razor 已重写" -ForegroundColor Green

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
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/>
                        <circle cx="12" cy="7" r="4"/>
                    </svg>
                </span>
                用户管理
            </h5>
        </div>
        <div class="ref-toolbar-right">
            <input class="ref-search-input" placeholder="搜索用户名..." @bind="_keyword" @bind:event="oninput" />
            <button class="ref-btn" @onclick="ApplySearch">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <circle cx="11" cy="11" r="8"/>
                    <line x1="21" y1="21" x2="16.65" y2="16.65"/>
                </svg>
                查询
            </button>
            <button class="ref-btn ref-btn-primary" @onclick="OpenCreate">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5">
                    <line x1="12" y1="5" x2="12" y2="19"/>
                    <line x1="5" y1="12" x2="19" y2="12"/>
                </svg>
                新增
            </button>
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
                                        <svg width="16" height="16" class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                            <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                        </svg>
                                    </button>
                                    <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteAsync(row)">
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
Write-Host "Users.razor 已重写" -ForegroundColor Green

# ---------- 6. 清理缓存并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 7. 提交并推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "style(ui): enhance sidebar menu hierarchy with icons and unify services/monitor/users pages"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3