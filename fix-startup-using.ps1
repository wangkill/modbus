# ============================================================
# 修复 Startup.cs 缺失 using 指令
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

$startupFile = "ModbusPlatform.Web/Startup.cs"
if (!(Test-Path $startupFile)) {
    throw "找不到 $startupFile，请确认在解决方案根目录执行。"
}

$content = Get-Content $startupFile -Raw -Encoding UTF8
$modified = $false

# 补充 Microsoft.AspNetCore.Http
if ($content -notmatch "using Microsoft\.AspNetCore\.Http;") {
    $content = "using Microsoft.AspNetCore.Http;`r`n" + $content
    $modified = $true
    Write-Host "已添加 using Microsoft.AspNetCore.Http;" -ForegroundColor Green
}

# 补充 Microsoft.Net.Http.Headers
if ($content -notmatch "using Microsoft\.Net\.Http\.Headers;") {
    $content = "using Microsoft.Net.Http.Headers;`r`n" + $content
    $modified = $true
    Write-Host "已添加 using Microsoft.Net.Http.Headers;" -ForegroundColor Green
}

if ($modified) {
    Set-Content -Path $startupFile -Value $content -Encoding UTF8
    Write-Host "Startup.cs 已更新。" -ForegroundColor Green
} else {
    Write-Host "所需的 using 指令已存在，无需修改。" -ForegroundColor Yellow
}

Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建仍然失败，请查看上面的错误信息"
}

Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add ModbusPlatform.Web/Startup.cs
git commit -m "fix(auth): add missing using directives for CookieSecurePolicy and SameSiteMode"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3