# ============================================================
# 登录无响应问题综合修复脚本
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

# ---------- 1. 检查并修复 Login.cshtml 中的表单方法 ----------
$loginView = "ModbusPlatform.Web/Pages/Account/Login.cshtml"
if (Test-Path $loginView) {
    $content = Get-Content $loginView -Raw -Encoding UTF8
    $original = $content

    # 确保 form 标签包含 method="post"
    $content = $content -replace '<form(?![^>]*\bmethod\s*=\s*"post")', '<form method="post"'

    if ($content -ne $original) {
        Set-Content -Path $loginView -Value $content -Encoding UTF8
        Write-Host "已修复 Login.cshtml：为 <form> 标签添加了 method=`"post`"" -ForegroundColor Green
    } else {
        Write-Host "Login.cshtml 的 <form> 标签已包含 method=`"post`"，跳过。" -ForegroundColor Yellow
    }

    # 检查是否存在表单嵌套
    if ($content -match '<form[^>]*>[\s\S]*?<form[^>]*>') {
        Write-Host "警告：检测到 Login.cshtml 可能存在表单嵌套，请手动检查。" -ForegroundColor Yellow
    }
} else {
    Write-Host "未找到 $loginView" -ForegroundColor Red
}

# ---------- 2. 检查 Startup.cs 中间件顺序与端点映射 ----------
$startupFile = "ModbusPlatform.Web/Startup.cs"
if (Test-Path $startupFile) {
    $content = Get-Content $startupFile -Raw -Encoding UTF8

    # 检查 UseAuthentication / UseAuthorization 是否存在
    if ($content -notmatch "app\.UseAuthentication\(\)") {
        Write-Host "警告：Startup.cs 中缺少 app.UseAuthentication()。" -ForegroundColor Yellow
    }
    if ($content -notmatch "app\.UseAuthorization\(\)") {
        Write-Host "警告：Startup.cs 中缺少 app.UseAuthorization()。" -ForegroundColor Yellow
    }

    # 检查 MapRazorPages 和 MapBlazorHub
    if ($content -notmatch "endpoints\.MapRazorPages\(\)") {
        Write-Host "警告：Startup.cs 中缺少 endpoints.MapRazorPages()，登录页的 POST 处理可能无效。" -ForegroundColor Yellow
    }
    if ($content -notmatch "endpoints\.MapBlazorHub\(\)") {
        Write-Host "警告：Startup.cs 中缺少 endpoints.MapBlazorHub()。" -ForegroundColor Yellow
    }

    # 检查 UseAntiforgery 是否在认证之前（如有）
    $authIndex = $content.IndexOf("app.UseAuthentication()")
    $antiforgeryIndex = $content.IndexOf("app.UseAntiforgery()")
    if ($antiforgeryIndex -ge 0 -and $authIndex -ge 0 -and $antiforgeryIndex -lt $authIndex) {
        Write-Host "警告：UseAntiforgery() 在 UseAuthentication() 之前，顺序可能导致登录问题。请手动调整顺序。" -ForegroundColor Yellow
    }
} else {
    Write-Host "未找到 $startupFile" -ForegroundColor Red
}

# ---------- 3. 检查 Login.cshtml.cs 的 OnPostAsync 可访问性 ----------
$loginModel = "ModbusPlatform.Web/Pages/Account/Login.cshtml.cs"
if (Test-Path $loginModel) {
    $content = Get-Content $loginModel -Raw -Encoding UTF8
    if ($content -notmatch "public\s+async\s+Task<IActionResult>\s+OnPostAsync\s*\(") {
        Write-Host "警告：Login.cshtml.cs 中的 OnPostAsync 方法可能不是 public，或签名不正确。Razor Pages 要求处理程序为 public 方法。" -ForegroundColor Yellow
    } else {
        Write-Host "Login.cshtml.cs 的 OnPostAsync 方法签名正常。" -ForegroundColor Green
    }
} else {
    Write-Host "未找到 $loginModel" -ForegroundColor Red
}

# ---------- 4. 提示：检查浏览器 Network 面板 ----------
Write-Host "`n>>> 请打开浏览器开发者工具 (F12) -> Network 标签页，再次点击登录，观察请求：" -ForegroundColor Cyan
Write-Host "  - 如果请求方法是 GET，请重点检查 Login.cshtml 的 <form> 标签。" -ForegroundColor White
Write-Host "  - 如果请求方法是 POST 但状态码是 302/400，请检查中间件顺序和防伪配置。" -ForegroundColor White
Write-Host "  - 如果请求是 POST 且一直 Pending 或失败，请检查 Blazor Hub 连接是否正常。" -ForegroundColor White