# ============================================================
# 修复登录页 HTTP 400 错误（Antiforgery & 端点配置）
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

# ---------- 1. 检查 Login.cshtml 中的表单 ----------
$loginView = "ModbusPlatform.Web/Pages/Account/Login.cshtml"
if (Test-Path $loginView) {
    $content = Get-Content $loginView -Raw -Encoding UTF8
    $original = $content

    # 确保 form 标签包含 method="post"
    $content = $content -replace '<form(?![^>]*\bmethod\s*=\s*"post")', '<form method="post"'

    # 确保表单内包含防伪令牌
    if ($content -notmatch "@Html.AntiForgeryToken\(\)") {
        $content = $content -replace '(<form method="post">)', "`$1`r`n    @Html.AntiForgeryToken()"
        Write-Host "已在 Login.cshtml 的表单中添加 @Html.AntiForgeryToken()" -ForegroundColor Green
    }

    if ($content -ne $original) {
        Set-Content -Path $loginView -Value $content -Encoding UTF8
        Write-Host "Login.cshtml 已更新。" -ForegroundColor Green
    } else {
        Write-Host "Login.cshtml 检查通过，无需修改。" -ForegroundColor Yellow
    }
}

# ---------- 2. 修改 Startup.cs ----------
$startupFile = "ModbusPlatform.Web/Startup.cs"
if (Test-Path $startupFile) {
    $content = Get-Content $startupFile -Raw -Encoding UTF8
    $modified = $false

    # 2.1 添加 AddAntiforgery 配置（如果尚未配置）
    if ($content -notmatch "AddAntiforgery\s*\(") {
        $content = $content -replace '(services\.AddRazorPages\(\);)', @"
services.AddAntiforgery(options =>
            {
                options.Cookie.Path = "/";
                options.Cookie.SecurePolicy = CookieSecurePolicy.SameAsRequest;
                options.Cookie.SameSite = SameSiteMode.Lax;
            });

            `$1
"@
        $modified = $true
        Write-Host "已在 Startup.cs 中添加 AddAntiforgery 配置。" -ForegroundColor Green
    }

    # 2.2 确保端点映射包含 MapRazorPages
    if ($content -notmatch "endpoints\.MapRazorPages\(\)") {
        $content = $content -replace '(endpoints\.MapBlazorHub\(\);)', "`$1`r`n                endpoints.MapRazorPages();"
        $modified = $true
        Write-Host "已在 Startup.cs 的端点映射中添加 MapRazorPages()。" -ForegroundColor Green
    }

    if ($modified) {
        Set-Content -Path $startupFile -Value $content -Encoding UTF8
        Write-Host "Startup.cs 已更新。" -ForegroundColor Green
    } else {
        Write-Host "Startup.cs 检查通过，无需修改。" -ForegroundColor Yellow
    }
}

# ---------- 3. 清理缓存并构建 ----------
Write-Host "`n>>> 清理缓存并重新构建..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

Write-Host "`n>>> 修复脚本执行完成。" -ForegroundColor Green
Write-Host "请重新启动应用 (dotnet run --project ModbusPlatform.Web)，然后再次尝试访问 /Account/Login。" -ForegroundColor Cyan