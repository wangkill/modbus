# ============================================================
# 修复 SameSiteMode 命名空间歧义 (CS0104)
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

$startupFile = "ModbusPlatform.Web/Startup.cs"
if (!(Test-Path $startupFile)) {
    throw "找不到 $startupFile，请确认在解决方案根目录执行。"
}

$content = Get-Content $startupFile -Raw -Encoding UTF8

# 移除导致歧义的 Microsoft.Net.Http.Headers using
if ($content -match "using Microsoft\.Net\.Http\.Headers;") {
    $content = $content -replace "using Microsoft\.Net\.Http\.Headers;\r?\n?", ""
    Set-Content -Path $startupFile -Value $content -Encoding UTF8
    Write-Host "已移除 Startup.cs 中的 using Microsoft.Net.Http.Headers; 以消除歧义。" -ForegroundColor Green
} else {
    Write-Host "未找到 using Microsoft.Net.Http.Headers;，可能已移除。" -ForegroundColor Yellow
}

# 清理缓存并构建
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建仍然失败，请查看上面的错误信息"
}

# 提交推送
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add ModbusPlatform.Web/Startup.cs
git commit -m "fix(auth): remove ambiguous SameSiteMode namespace reference"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green