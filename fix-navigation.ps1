# ============================================================
# 修复 RedirectToLogin 的 NavigationException
# 核心：异步等待认证状态 + forceLoad 整页跳转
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

# ---------- 1. 重写 RedirectToLogin.razor ----------
Write-File "ModbusPlatform.Web/Shared/RedirectToLogin.razor" @'
@inject NavigationManager NavigationManager
@inject AuthenticationStateProvider AuthStateProvider
@attribute [Microsoft.AspNetCore.Authorization.AllowAnonymous]

@code {
    protected override async Task OnInitializedAsync()
    {
        // 等待认证状态初始化完成，避免 Blazor Server 启动阶段的空窗期误判
        var authState = await AuthStateProvider.GetAuthenticationStateAsync();
        var isAuthenticated = authState.User.Identity?.IsAuthenticated ?? false;

        if (!isAuthenticated)
        {
            // 获取当前相对路径作为 returnUrl，登录后可以回到原页面
            var currentRelativePath = NavigationManager.ToBaseRelativePath(NavigationManager.Uri);
            var loginUrl = $"/Account/Login?returnUrl={Uri.EscapeDataString("/" + currentRelativePath)}";

            // 关键：forceLoad: true 强制浏览器发起完整 HTTP 请求，
            // 因为 /Account/Login 是 Razor Page，不属于 Blazor 的客户端路由体系。
            // NavigationException 是 Blazor 的正常控制流异常，框架会捕获并完成跳转，
            // 不需要 try-catch 捕获，也不应该被当作错误处理。
            NavigationManager.NavigateTo(loginUrl, forceLoad: true);
        }
    }
}
'@

# ---------- 2. 检查 App.razor 中 NotAuthorized 的嵌套位置 ----------
$appFile = "ModbusPlatform.Web/App.razor"
if (Test-Path $appFile) {
    $content = Get-Content $appFile -Raw -Encoding UTF8

    # 检查 NotAuthorized 是否错误地放在了 AuthorizeRouteView 外部
    if ($content -match '<NotAuthorized>' -and $content -notmatch '<AuthorizeRouteView[^>]*>[\s\S]*?<NotAuthorized>') {
        Write-Host "警告：App.razor 中 <NotAuthorized> 没有嵌套在 <AuthorizeRouteView> 内部。" -ForegroundColor Yellow
        Write-Host "请手动确认 App.razor 结构，<NotAuthorized> 必须是 <AuthorizeRouteView> 的子元素。" -ForegroundColor Yellow
    } else {
        Write-Host "App.razor 中 <NotAuthorized> 嵌套位置正确。" -ForegroundColor Green
    }
} else {
    Write-Host "未找到 $appFile" -ForegroundColor Red
}

# ---------- 3. 清理缓存并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 4. 提交推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "fix(auth): make RedirectToLogin async with forceLoad to avoid NavigationException"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3