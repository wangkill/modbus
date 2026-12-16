# ============================================================
# 阶段 8 修复：Startup.cs 注册 AddAntDesign()
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

$startupPath = "ModbusPlatform.Web/Startup.cs"
if (!(Test-Path $startupPath)) {
    throw "找不到 $startupPath，请确认在解决方案根目录执行。"
}

$content = Get-Content $startupPath -Raw -Encoding UTF8

if ($content -match "AddAntDesign") {
    Write-Host "AddAntDesign() 已注册，跳过。" -ForegroundColor Yellow
} else {
    # 在 AddRazorPages() 之前插入 services.AddAntDesign();
    $content = $content -replace '(services\.AddRazorPages\(\);)', @"
services.AddAntDesign();

            `$1
"@
    Set-Content -Path $startupPath -Value $content -Encoding UTF8
    Write-Host "已在 Startup.cs 中注册 services.AddAntDesign();" -ForegroundColor Green
}

# 清理缓存并构建
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# 提交推送
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "fix(ui): register AntDesign services via AddAntDesign() in Startup"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green