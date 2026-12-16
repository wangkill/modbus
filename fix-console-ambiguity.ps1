# ============================================================
# 修复 Console 命名空间歧义：
# BootstrapBlazor.Components.Console vs System.Console
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

Write-Host ">>> 扫描并修复所有 .razor 文件中的 Console 引用..." -ForegroundColor Cyan

$changedFiles = @()

Get-ChildItem -Path "ModbusPlatform.Web" -Recurse -Include "*.razor" |
    Where-Object { $_.FullName -notmatch "\\(bin|obj)\\" } |
    ForEach-Object {
        $file = $_.FullName
        $content = Get-Content $file -Raw -Encoding UTF8
        $original = $content

        # 只替换未限定命名空间的 Console.，避免重复变成 System.System.Console.
        $content = $content -replace '(?<!System\.)Console\.', 'System.Console.'

        if ($content -ne $original) {
            Set-Content -Path $file -Value $content -Encoding UTF8
            $changedFiles += $_.FullName
            Write-Host "已修复: $($_.FullName)" -ForegroundColor Green
        }
    }

if ($changedFiles.Count -eq 0) {
    Write-Host "未检测到需要修复的 Console 引用。" -ForegroundColor Yellow
}

# ---------- 清理缓存 ----------
Write-Host ">>> 清理 bin/obj..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

# ---------- 构建 ----------
Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建仍然失败，请查看上面的错误信息"
}

# ---------- 提交推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "fix(web): qualify Console as System.Console to resolve BootstrapBlazor ambiguity"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3