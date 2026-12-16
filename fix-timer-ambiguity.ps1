# ============================================================
# 修复 Monitor.razor 中 Timer 命名空间歧义
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

$file = "ModbusPlatform.Web/Pages/Monitor.razor"
if (!(Test-Path $file)) {
    throw "找不到 $file，请确认在解决方案根目录执行。"
}

$content = Get-Content $file -Raw -Encoding UTF8
$original = $content

# 字段声明
$content = $content -replace 'private\s+Timer\s+_timer;', 'private System.Threading.Timer _timer;'

# new Timer(
$content = $content -replace 'new\s+Timer\s*\(', 'new System.Threading.Timer('

if ($content -eq $original) {
    Write-Host "未检测到需要替换的 Timer，可能已经修复过。" -ForegroundColor Yellow
} else {
    Set-Content -Path $file -Value $content -Encoding UTF8
    Write-Host "已修复 Monitor.razor：Timer → System.Threading.Timer" -ForegroundColor Green
}

# 清理缓存
Write-Host ">>> 清理 bin/obj..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

# 构建
Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建仍然失败，请查看上面的错误信息"
}

# 提交推送
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add ModbusPlatform.Web/Pages/Monitor.razor
git commit -m "fix(web): qualify Timer as System.Threading.Timer in Monitor page"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3