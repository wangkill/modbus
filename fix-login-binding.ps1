# ============================================================
# 修复登录表单模型绑定为空：
# 显式 name 属性 + OnPostAsync 空值检查 + returnUrl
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

# ---------- 1. 重写 Login.cshtml：显式 name 属性 ----------
Write-File "ModbusPlatform.Web/Pages/Account/Login.cshtml" @'
@page
@model ModbusPlatform.Web.Pages.Account.LoginModel
@{
    ViewData["Title"] = "登录";
}

<div style="max-width: 380px; margin: 100px auto; padding: 32px; background: #fff; border-radius: 8px; box-shadow: 0 2px 12px rgba(0,0,0,0.08); font-family: 'Segoe UI', 'Microsoft YaHei', sans-serif;">
    <h2 style="text-align: center; margin-bottom: 8px; color: #001529;">Modbus 管理平台</h2>
    <p style="text-align: center; color: #999; margin-bottom: 24px; font-size: 13px;">请使用后台账号登录</p>

    @if (!string.IsNullOrEmpty(Model.ErrorMessage))
    {
        <div style="background: #fff2f0; border: 1px solid #ffccc7; color: #cf1322; padding: 8px 12px; border-radius: 4px; margin-bottom: 16px; font-size: 13px;">
            @Model.ErrorMessage
        </div>
    }

    <form method="post">
        @Html.AntiForgeryToken()
        <div style="margin-bottom: 16px;">
            <label for="UserName" style="display: block; margin-bottom: 6px; font-weight: 500; color: #333;">用户名</label>
            <input type="text" name="UserName" id="UserName" value="@Model.UserName"
                   autocomplete="username" required
                   style="width: 100%; padding: 8px 12px; border: 1px solid #d9d9d9; border-radius: 4px; box-sizing: border-box;" />
        </div>
        <div style="margin-bottom: 20px;">
            <label for="Password" style="display: block; margin-bottom: 6px; font-weight: 500; color: #333;">密码</label>
            <input type="password" name="Password" id="Password"
                   autocomplete="current-password" required
                   style="width: 100%; padding: 8px 12px; border: 1px solid #d9d9d9; border-radius: 4px; box-sizing: border-box;" />
        </div>
        <button type="submit"
                style="width: 100%; padding: 10px; background: #1890ff; color: #fff; border: none; border-radius: 4px; font-size: 15px; cursor: pointer;">
            登录
        </button>
    </form>
</div>
'@

# ---------- 2. 重写 Login.cshtml.cs：空值检查 + 日志 + returnUrl ----------
Write-File "ModbusPlatform.Web/Pages/Account/Login.cshtml.cs" @'
using System;
using System.Collections.Generic;
using System.Security.Claims;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using ModbusPlatform.Application.Interfaces;

namespace ModbusPlatform.Web.Pages.Account
{
    public class LoginModel : PageModel
    {
        private readonly IAuthService _authService;

        public LoginModel(IAuthService authService)
        {
            _authService = authService;
        }

        [BindProperty] public string UserName { get; set; }
        [BindProperty] public string Password { get; set; }
        public string ErrorMessage { get; set; }

        public void OnGet()
        {
        }

        public async Task<IActionResult> OnPostAsync()
        {
            Console.WriteLine($"[Login] OnPostAsync UserName='{UserName}', Password.Length={Password?.Length ?? 0}");

            if (string.IsNullOrWhiteSpace(UserName) || string.IsNullOrEmpty(Password))
            {
                ErrorMessage = "请输入用户名和密码";
                return Page();
            }

            var user = await _authService.ValidateUserAsync(UserName.Trim(), Password);
            if (user == null)
            {
                ErrorMessage = "用户名或密码错误";
                return Page();
            }

            var claims = new List<Claim>
            {
                new Claim(ClaimTypes.NameIdentifier, user.Id.ToString()),
                new Claim(ClaimTypes.Name, user.UserName),
                new Claim("DisplayName", user.DisplayName ?? user.UserName)
            };

            foreach (var ur in user.UserRoles)
            {
                if (ur.Role != null)
                    claims.Add(new Claim(ClaimTypes.Role, ur.Role.Name));
            }

            var identity = new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme);
            await HttpContext.SignInAsync(
                CookieAuthenticationDefaults.AuthenticationScheme,
                new ClaimsPrincipal(identity));

            var returnUrl = Request.Query["returnUrl"].ToString();
            if (string.IsNullOrWhiteSpace(returnUrl) || !Url.IsLocalUrl(returnUrl))
                returnUrl = "/";

            return Redirect(returnUrl);
        }
    }
}
'@

# ---------- 3. 确保 _ViewImports.cshtml 含 TagHelper ----------
$viewImports = "ModbusPlatform.Web/Pages/_ViewImports.cshtml"
if (Test-Path $viewImports) {
    $c = Get-Content $viewImports -Raw -Encoding UTF8
    if ($c -notmatch "addTagHelper") {
        $c += "`r`n@addTagHelper *, Microsoft.AspNetCore.Mvc.TagHelpers`r`n"
        Set-Content -Path $viewImports -Value $c -Encoding UTF8
        Write-Host "已在 Pages/_ViewImports.cshtml 中添加 @addTagHelper" -ForegroundColor Green
    } else {
        Write-Host "Pages/_ViewImports.cshtml 已包含 addTagHelper" -ForegroundColor Yellow
    }
} else {
    Write-File $viewImports @'
@using ModbusPlatform.Web
@namespace ModbusPlatform.Web.Pages
@addTagHelper *, Microsoft.AspNetCore.Mvc.TagHelpers
'@
    Write-Host "已创建 Pages/_ViewImports.cshtml" -ForegroundColor Green
}

# ---------- 4. 清理缓存并构建 ----------
Write-Host ">>> 清理 bin/obj..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 5. 提交并推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "fix(auth): use explicit form names to ensure login model binding receives credentials"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3