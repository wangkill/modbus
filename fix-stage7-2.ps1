# ============================================================
# 阶段 7 二次修复：正确的目录重命名 + 后续步骤
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

# ---------- 1. 重命名 Pages/System → Pages/SysManage（用 Move-Item）----------
$oldDir = "ModbusPlatform.Web/Pages/System"
$newDir = "ModbusPlatform.Web/Pages/SysManage"

if (Test-Path $oldDir) {
    if (Test-Path $newDir) {
        Write-Host "目标文件夹 $newDir 已存在，将合并内容。" -ForegroundColor Yellow
        Move-Item "$oldDir\*" $newDir -Force
        Remove-Item $oldDir -Recurse -Force
    } else {
        Move-Item -Path $oldDir -Destination $newDir
        Write-Host "已重命名: Pages/System → Pages/SysManage" -ForegroundColor Green
    }
} else {
    Write-Host "Pages/System 不存在（可能已重命名完成），跳过。" -ForegroundColor Yellow
}

# ---------- 2. 更新三个页面的路由：/system/xxx → /sys/xxx ----------
$routes = @{
    "ModbusPlatform.Web/Pages/SysManage/Users.razor" = @("/system/users", "/sys/users")
    "ModbusPlatform.Web/Pages/SysManage/Roles.razor" = @("/system/roles", "/sys/roles")
    "ModbusPlatform.Web/Pages/SysManage/Menus.razor" = @("/system/menus", "/sys/menus")
}

foreach ($kv in $routes.GetEnumerator()) {
    $file = $kv.Key
    if (Test-Path $file) {
        $c = Get-Content $file -Raw -Encoding UTF8
        $c = $c -replace [regex]::Escape($kv.Value[0]), $kv.Value[1]
        Set-Content -Path $file -Value $c -Encoding UTF8
        Write-Host "已更新路由: $file → $($kv.Value[1])" -ForegroundColor Green
    } else {
        Write-Host "未找到文件: $file" -ForegroundColor Yellow
    }
}

# ---------- 3. 更新 Startup.cs 种子菜单路径 ----------
$seedFile = "ModbusPlatform.Web/Startup.cs"
if (Test-Path $seedFile) {
    $c = Get-Content $seedFile -Raw -Encoding UTF8
    $c = $c -replace '/system/users', '/sys/users'
    $c = $c -replace '/system/roles', '/sys/roles'
    $c = $c -replace '/system/menus', '/sys/menus'
    Set-Content -Path $seedFile -Value $c -Encoding UTF8
    Write-Host "已更新 Startup.cs 中的种子菜单路径" -ForegroundColor Green
}

# ---------- 4. 重写 _Imports.razor ----------
$imports = @"
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Net.Http
@using System.Threading
@using System.Threading.Tasks
@using Microsoft.AspNetCore.Authorization
@using Microsoft.AspNetCore.Components.Authorization
@using Microsoft.AspNetCore.Components.Forms
@using Microsoft.AspNetCore.Components.Routing
@using Microsoft.AspNetCore.Components.Web
@using Microsoft.JSInterop
@using ModbusPlatform.Web
@using ModbusPlatform.Web.Shared
@using AntDesign
"@
Set-Content -Path "ModbusPlatform.Web/_Imports.razor" -Value $imports -Encoding UTF8
Write-Host "已重写 _Imports.razor" -ForegroundColor Green

# ---------- 5. 清理 bin/obj/.vs ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

# ---------- 6. 重新构建 ----------
Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建仍然失败，请查看上面的错误信息"
}

# ---------- 7. 提交推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "fix(web): rename System folder to SysManage, update routes, complete _Imports.razor"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3