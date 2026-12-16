# ============================================================
# 阶段 8：Ant Design Layout + Dashboard 首页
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

# ---------- 1. MainLayout.razor 重写 ----------
Write-File "ModbusPlatform.Web/Shared/MainLayout.razor" @'
@inherits LayoutComponentBase
@using Microsoft.AspNetCore.Components.Authorization
@using System.Security.Claims

<Layout Style="min-height: 100vh;">
    <Sider Width="220" Style="overflow: auto; height: 100vh; position: sticky; top: 0; left: 0;">
        <NavMenu />
    </Sider>
    <Layout>
        <Header Style="background: #fff; padding: 0 24px; display: flex; justify-content: space-between; align-items: center; box-shadow: 0 1px 4px rgba(0,21,41,.08); height: 56px; line-height: 56px;">
            <div style="font-size: 16px; font-weight: 500; color: #001529;">Modbus 管理平台</div>
            <div style="display: flex; align-items: center; gap: 16px;">
                <span style="color: #666;">@_displayName</span>
                <a href="/Account/Logout" style="color: #ff4d4f; text-decoration: none;">退出登录</a>
            </div>
        </Header>
        <Content Style="margin: 16px; padding: 24px; background: #fff; border-radius: 8px; min-height: calc(100vh - 88px);">
            @Body
        </Content>
    </Layout>
</Layout>

@code {
    [CascadingParameter] private Task<AuthenticationState> AuthenticationStateTask { get; set; }
    private string _displayName = "";

    protected override async Task OnInitializedAsync()
    {
        try
        {
            if (AuthenticationStateTask != null)
            {
                var state = await AuthenticationStateTask;
                _displayName = state.User.FindFirst("DisplayName")?.Value
                    ?? state.User.Identity?.Name
                    ?? "用户";
            }
        }
        catch
        {
            _displayName = "用户";
        }
    }
}
'@

# ---------- 2. MainLayout.razor.css 清空 ----------
Write-File "ModbusPlatform.Web/Shared/MainLayout.razor.css" @'
/* 由 Ant Design Layout 接管，无需额外样式 */
'@

# ---------- 3. Index.razor 重写为 Dashboard ----------
Write-File "ModbusPlatform.Web/Pages/Index.razor" @'
@page "/"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager

<PageTitle>首页</PageTitle>

<h2 style="margin-bottom: 24px; color: #001529;">欢迎使用 Modbus 管理平台</h2>

<div style="display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 16px; margin-bottom: 24px;">
    <Card>
        <div style="text-align: center;">
            <div style="font-size: 14px; color: #666;">服务总数</div>
            <div style="font-size: 32px; font-weight: 600; margin-top: 8px; color: #1890ff;">@_totalServices</div>
        </div>
    </Card>
    <Card>
        <div style="text-align: center;">
            <div style="font-size: 14px; color: #666;">运行中</div>
            <div style="font-size: 32px; font-weight: 600; margin-top: 8px; color: #52c41a;">@_runningCount</div>
        </div>
    </Card>
    <Card>
        <div style="text-align: center;">
            <div style="font-size: 14px; color: #666;">Server 数量</div>
            <div style="font-size: 32px; font-weight: 600; margin-top: 8px;">@_serverCount</div>
        </div>
    </Card>
    <Card>
        <div style="text-align: center;">
            <div style="font-size: 14px; color: #666;">Master 数量</div>
            <div style="font-size: 32px; font-weight: 600; margin-top: 8px;">@_masterCount</div>
        </div>
    </Card>
</div>

<Card Title="快速入口">
    <div style="display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 16px;">
        <a href="/services" style="display: block; padding: 24px; background: #f0f5ff; border-radius: 8px; text-align: center; text-decoration: none; color: inherit;">
            <div style="font-size: 28px; margin-bottom: 8px;">🔌</div>
            <div style="font-weight: 500; color: #001529;">服务管理</div>
            <div style="color: #999; font-size: 12px; margin-top: 4px;">配置 Server 和 Master</div>
        </a>
        <a href="/monitor" style="display: block; padding: 24px; background: #f6ffed; border-radius: 8px; text-align: center; text-decoration: none; color: inherit;">
            <div style="font-size: 28px; margin-bottom: 8px;">📊</div>
            <div style="font-weight: 500; color: #001529;">实时监控</div>
            <div style="color: #999; font-size: 12px; margin-top: 4px;">查看数据点当前值</div>
        </a>
        <a href="/sys/users" style="display: block; padding: 24px; background: #fff7e6; border-radius: 8px; text-align: center; text-decoration: none; color: inherit;">
            <div style="font-size: 28px; margin-bottom: 8px;">👥</div>
            <div style="font-weight: 500; color: #001529;">用户管理</div>
            <div style="color: #999; font-size: 12px; margin-top: 4px;">管理系统用户</div>
        </a>
        <a href="/sys/roles" style="display: block; padding: 24px; background: #fff1f0; border-radius: 8px; text-align: center; text-decoration: none; color: inherit;">
            <div style="font-size: 28px; margin-bottom: 8px;">🔐</div>
            <div style="font-weight: 500; color: #001529;">角色管理</div>
            <div style="color: #999; font-size: 12px; margin-top: 4px;">配置角色与权限</div>
        </a>
    </div>
</Card>

@code {
    private int _totalServices;
    private int _runningCount;
    private int _serverCount;
    private int _masterCount;

    protected override async Task OnInitializedAsync()
    {
        await LoadStatsAsync();
    }

    private async Task LoadStatsAsync()
    {
        using var db = DbFactory.CreateDbContext();
        var services = await db.ModbusServices.ToListAsync();
        _totalServices = services.Count;
        _serverCount = services.Count(s => s.Role == ModbusRole.Server);
        _masterCount = services.Count(s => s.Role == ModbusRole.Master);
        _runningCount = services.Count(s => RuntimeManager.IsRunning(s.Id));
    }
}
'@

# ---------- 4. _Host.cshtml 移除 Bootstrap 链接（如存在）----------
$hostFile = "ModbusPlatform.Web/Pages/_Host.cshtml"
if (Test-Path $hostFile) {
    $content = Get-Content $hostFile -Raw -Encoding UTF8

    $before = $content

    # 移除 bootstrap css 引用
    $content = $content -replace '<link\s+rel="stylesheet"\s+href="css/bootstrap/[^"]+"\s*/>', ''
    $content = $content -replace '<link\s+rel="stylesheet"\s+href="css/bootstrap/bootstrap[^"]*"\s*/>', ''
    $content = $content -replace '<link\s+href="css/bootstrap/[^"]+"\s+rel="stylesheet"\s*/>', ''

    if ($content -ne $before) {
        Set-Content -Path $hostFile -Value $content -Encoding UTF8
        Write-Host "_Host.cshtml 已移除 Bootstrap CSS 引用" -ForegroundColor Green
    } else {
        Write-Host "_Host.cshtml 中未检测到 Bootstrap CSS 引用，跳过。" -ForegroundColor Yellow
    }
}

# ---------- 5. 清理缓存并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建阶段 8..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 6. 提交推送 ----------
Write-Host ">>> 提交并推送阶段 8..." -ForegroundColor Cyan
git add .
git commit -m "feat(ui): use Ant Design layout, add dashboard home page and header user bar"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 阶段 8 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 5