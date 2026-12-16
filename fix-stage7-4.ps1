# ============================================================
# 阶段 7 最终修复：ActionColumn 使用 ChildContent + Context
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

# ---------- 1. Users.razor ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Users.razor" @'
@page "/sys/users"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.AspNetCore.Identity
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IPasswordHasher<AppUser> PasswordHasher

<PageTitle>用户管理</PageTitle>

<h2 style="margin-bottom: 16px;">用户管理</h2>

<div style="margin-bottom: 16px;">
    <Button Type="@ButtonType.Primary" OnClick="OpenCreate">新建用户</Button>
</div>

<Table TItem="UserRow" DataSource="@_rows" Loading="@_loading" Size="TableSize.Middle">
    <ChildContent Context="row">
        <PropertyColumn Property="c => c.UserName" Title="用户名" />
        <PropertyColumn Property="c => c.DisplayName" Title="显示名" />
        <PropertyColumn Property="c => c.RoleNames" Title="角色" />
        <PropertyColumn Property="c => c.EnabledText" Title="状态" />
        <ActionColumn Title="操作">
            <Button Size="ButtonSize.Small" OnClick="@(() => OpenEdit(row))">编辑</Button>
            <Button Size="ButtonSize.Small" Danger="true"
                    style="margin-left: 6px;"
                    OnClick="@(() => DeleteAsync(row))">删除</Button>
        </ActionColumn>
    </ChildContent>
</Table>

<Modal Title="@_modalTitle" Visible="@_visible" OnOk="SaveAsync" OnCancel="CloseModal"
       ConfirmLoading="@_saving" DestroyOnClose>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">用户名</label>
        <Input TValue="string" @bind-Value="_model.UserName" Disabled="@_isEdit" Placeholder="用户名" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">显示名</label>
        <Input TValue="string" @bind-Value="_model.DisplayName" Placeholder="显示名" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">
            密码 @(_isEdit ? "(留空则不修改)" : "")
        </label>
        <Input TValue="string" @bind-Value="_model.Password" Type="password" Placeholder="密码" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">启用</label>
        <Switch @bind-Checked="_model.Enabled" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">角色</label>
        @foreach (var r in _allRoles)
        {
            <label style="display: block; margin-bottom: 4px; cursor: pointer;">
                <input type="checkbox"
                       checked="@_model.RoleIds.Contains(r.Id)"
                       @onchange="e => ToggleRole(r.Id, (bool)e.Value)"
                       style="margin-right: 6px;" />
                @r.Name
                <span style="color: #999; margin-left: 6px;">@r.Description</span>
            </label>
        }
    </div>
</Modal>

@code {
    private List<UserRow> _rows = new();
    private List<AppRole> _allRoles = new();
    private bool _loading = true;
    private bool _visible = false;
    private bool _saving = false;
    private bool _isEdit = false;
    private string _modalTitle = "新建用户";
    private UserModel _model = new UserModel();
    private Guid? _editingId;

    protected override async Task OnInitializedAsync()
    {
        await LoadAsync();
    }

    private async Task LoadAsync()
    {
        _loading = true;
        using var db = DbFactory.CreateDbContext();

        _allRoles = await db.AppRoles.OrderBy(r => r.Name).ToListAsync();

        var users = await db.AppUsers
            .Include(u => u.UserRoles).ThenInclude(ur => ur.Role)
            .OrderBy(u => u.UserName)
            .ToListAsync();

        _rows = users.Select(u => new UserRow
        {
            Id = u.Id,
            UserName = u.UserName,
            DisplayName = u.DisplayName ?? "",
            Enabled = u.Enabled,
            EnabledText = u.Enabled ? "启用" : "禁用",
            RoleNames = string.Join(", ", u.UserRoles.Select(ur => ur.Role.Name)),
            RoleIds = u.UserRoles.Select(ur => ur.RoleId).ToList()
        }).ToList();

        _loading = false;
    }

    private void OpenCreate()
    {
        _isEdit = false;
        _editingId = null;
        _modalTitle = "新建用户";
        _model = new UserModel { Enabled = true, RoleIds = new List<Guid>() };
        _visible = true;
    }

    private void OpenEdit(UserRow row)
    {
        _isEdit = true;
        _editingId = row.Id;
        _modalTitle = "编辑用户";
        _model = new UserModel
        {
            UserName = row.UserName,
            DisplayName = row.DisplayName,
            Enabled = row.Enabled,
            Password = "",
            RoleIds = new List<Guid>(row.RoleIds)
        };
        _visible = true;
    }

    private void CloseModal()
    {
        _visible = false;
    }

    private void ToggleRole(Guid roleId, bool isChecked)
    {
        if (isChecked)
        {
            if (!_model.RoleIds.Contains(roleId)) _model.RoleIds.Add(roleId);
        }
        else
        {
            _model.RoleIds.Remove(roleId);
        }
    }

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_model.UserName)) return;

        _saving = true;
        try
        {
            using var db = DbFactory.CreateDbContext();

            if (_isEdit && _editingId.HasValue)
            {
                var user = await db.AppUsers
                    .Include(u => u.UserRoles)
                    .FirstOrDefaultAsync(u => u.Id == _editingId.Value);
                if (user == null) return;

                user.DisplayName = _model.DisplayName;
                user.Enabled = _model.Enabled;

                if (!string.IsNullOrEmpty(_model.Password))
                    user.PasswordHash = PasswordHasher.HashPassword(user, _model.Password);

                db.UserRoles.RemoveRange(user.UserRoles);
                foreach (var rid in _model.RoleIds)
                    db.UserRoles.Add(new UserRole { UserId = user.Id, RoleId = rid });
            }
            else
            {
                if (string.IsNullOrWhiteSpace(_model.Password)) return;

                var user = new AppUser
                {
                    UserName = _model.UserName,
                    DisplayName = _model.DisplayName,
                    Enabled = _model.Enabled
                };
                user.PasswordHash = PasswordHasher.HashPassword(user, _model.Password);
                db.AppUsers.Add(user);
                await db.SaveChangesAsync();

                foreach (var rid in _model.RoleIds)
                    db.UserRoles.Add(new UserRole { UserId = user.Id, RoleId = rid });
            }

            await db.SaveChangesAsync();
            _visible = false;
            await LoadAsync();
        }
        finally
        {
            _saving = false;
        }
    }

    private async Task DeleteAsync(UserRow row)
    {
        using var db = DbFactory.CreateDbContext();
        var user = await db.AppUsers.FirstOrDefaultAsync(u => u.Id == row.Id);
        if (user != null)
        {
            db.AppUsers.Remove(user);
            await db.SaveChangesAsync();
        }
        await LoadAsync();
    }

    public class UserRow
    {
        public Guid Id { get; set; }
        public string UserName { get; set; }
        public string DisplayName { get; set; }
        public string RoleNames { get; set; }
        public string EnabledText { get; set; }
        public bool Enabled { get; set; }
        public List<Guid> RoleIds { get; set; }
    }

    public class UserModel
    {
        public string UserName { get; set; }
        public string DisplayName { get; set; }
        public string Password { get; set; }
        public bool Enabled { get; set; } = true;
        public List<Guid> RoleIds { get; set; } = new List<Guid>();
    }
}
'@

# ---------- 2. Roles.razor ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Roles.razor" @'
@page "/sys/roles"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory

<PageTitle>角色管理</PageTitle>

<h2 style="margin-bottom: 16px;">角色管理</h2>

<div style="margin-bottom: 16px;">
    <Button Type="@ButtonType.Primary" OnClick="OpenCreate">新建角色</Button>
</div>

<Table TItem="RoleRow" DataSource="@_rows" Loading="@_loading" Size="TableSize.Middle">
    <ChildContent Context="row">
        <PropertyColumn Property="c => c.Name" Title="角色名" />
        <PropertyColumn Property="c => c.Description" Title="描述" />
        <PropertyColumn Property="c => c.MenuNames" Title="已分配菜单" />
        <ActionColumn Title="操作">
            <Button Size="ButtonSize.Small" OnClick="@(() => OpenEdit(row))">编辑</Button>
            <Button Size="ButtonSize.Small" Danger="true"
                    style="margin-left: 6px;"
                    OnClick="@(() => DeleteAsync(row))">删除</Button>
        </ActionColumn>
    </ChildContent>
</Table>

<Modal Title="@_modalTitle" Visible="@_visible" OnOk="SaveAsync" OnCancel="CloseModal"
       ConfirmLoading="@_saving" DestroyOnClose>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">角色名</label>
        <Input TValue="string" @bind-Value="_model.Name" Placeholder="角色名" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">描述</label>
        <Input TValue="string" @bind-Value="_model.Description" Placeholder="描述" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 6px; font-weight: 500;">分配菜单</label>
        <div style="max-height: 320px; overflow-y: auto; border: 1px solid #f0f0f0; border-radius: 4px; padding: 8px;">
            @foreach (var item in _flatMenus)
            {
                <label style="display: block; padding: 4px 0; padding-left: @(item.Level * 20)px; cursor: pointer;">
                    <input type="checkbox"
                           checked="@_model.MenuIds.Contains(item.Id)"
                           @onchange="e => ToggleMenu(item.Id, (bool)e.Value)"
                           style="margin-right: 6px;" />
                    @item.Name
                </label>
            }
        </div>
    </div>
</Modal>

@code {
    private List<RoleRow> _rows = new();
    private List<FlatMenu> _flatMenus = new();
    private bool _loading = true;
    private bool _visible = false;
    private bool _saving = false;
    private bool _isEdit = false;
    private string _modalTitle = "新建角色";
    private RoleModel _model = new RoleModel();
    private Guid? _editingId;

    protected override async Task OnInitializedAsync()
    {
        await LoadAsync();
    }

    private async Task LoadAsync()
    {
        _loading = true;
        using var db = DbFactory.CreateDbContext();

        var allMenus = await db.AppMenus.OrderBy(m => m.SortOrder).ToListAsync();
        _flatMenus = FlattenMenus(allMenus, null, 0);

        var roles = await db.AppRoles
            .Include(r => r.RoleMenus).ThenInclude(rm => rm.Menu)
            .OrderBy(r => r.Name)
            .ToListAsync();

        _rows = roles.Select(r => new RoleRow
        {
            Id = r.Id,
            Name = r.Name,
            Description = r.Description ?? "",
            MenuNames = string.Join(", ", r.RoleMenus.Select(rm => rm.Menu.Name)),
            MenuIds = r.RoleMenus.Select(rm => rm.MenuId).ToList()
        }).ToList();

        _loading = false;
    }

    private List<FlatMenu> FlattenMenus(List<AppMenu> all, Guid? parentId, int level)
    {
        var result = new List<FlatMenu>();
        foreach (var m in all.Where(x => x.ParentId == parentId).OrderBy(x => x.SortOrder))
        {
            result.Add(new FlatMenu { Id = m.Id, Name = m.Name, Level = level });
            result.AddRange(FlattenMenus(all, m.Id, level + 1));
        }
        return result;
    }

    private void OpenCreate()
    {
        _isEdit = false;
        _editingId = null;
        _modalTitle = "新建角色";
        _model = new RoleModel { MenuIds = new List<Guid>() };
        _visible = true;
    }

    private void OpenEdit(RoleRow row)
    {
        _isEdit = true;
        _editingId = row.Id;
        _modalTitle = "编辑角色";
        _model = new RoleModel
        {
            Name = row.Name,
            Description = row.Description,
            MenuIds = new List<Guid>(row.MenuIds)
        };
        _visible = true;
    }

    private void CloseModal()
    {
        _visible = false;
    }

    private void ToggleMenu(Guid menuId, bool isChecked)
    {
        if (isChecked)
        {
            if (!_model.MenuIds.Contains(menuId)) _model.MenuIds.Add(menuId);
        }
        else
        {
            _model.MenuIds.Remove(menuId);
        }
    }

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_model.Name)) return;

        _saving = true;
        try
        {
            using var db = DbFactory.CreateDbContext();

            if (_isEdit && _editingId.HasValue)
            {
                var role = await db.AppRoles
                    .Include(r => r.RoleMenus)
                    .FirstOrDefaultAsync(r => r.Id == _editingId.Value);
                if (role == null) return;

                role.Name = _model.Name;
                role.Description = _model.Description;

                db.RoleMenus.RemoveRange(role.RoleMenus);
                foreach (var mid in _model.MenuIds)
                    db.RoleMenus.Add(new RoleMenu { RoleId = role.Id, MenuId = mid });
            }
            else
            {
                var role = new AppRole
                {
                    Name = _model.Name,
                    Description = _model.Description
                };
                db.AppRoles.Add(role);
                await db.SaveChangesAsync();

                foreach (var mid in _model.MenuIds)
                    db.RoleMenus.Add(new RoleMenu { RoleId = role.Id, MenuId = mid });
            }

            await db.SaveChangesAsync();
            _visible = false;
            await LoadAsync();
        }
        finally
        {
            _saving = false;
        }
    }

    private async Task DeleteAsync(RoleRow row)
    {
        using var db = DbFactory.CreateDbContext();
        var role = await db.AppRoles.FirstOrDefaultAsync(r => r.Id == row.Id);
        if (role != null)
        {
            db.AppRoles.Remove(role);
            await db.SaveChangesAsync();
        }
        await LoadAsync();
    }

    public class RoleRow
    {
        public Guid Id { get; set; }
        public string Name { get; set; }
        public string Description { get; set; }
        public string MenuNames { get; set; }
        public List<Guid> MenuIds { get; set; }
    }

    public class RoleModel
    {
        public string Name { get; set; }
        public string Description { get; set; }
        public List<Guid> MenuIds { get; set; } = new List<Guid>();
    }

    public class FlatMenu
    {
        public Guid Id { get; set; }
        public string Name { get; set; }
        public int Level { get; set; }
    }
}
'@

# ---------- 3. Menus.razor ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Menus.razor" @'
@page "/sys/menus"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory

<PageTitle>菜单管理</PageTitle>

<h2 style="margin-bottom: 16px;">菜单管理</h2>

<div style="margin-bottom: 16px;">
    <Button Type="@ButtonType.Primary" OnClick="OpenCreate">新建菜单</Button>
</div>

<Table TItem="MenuRow" DataSource="@_rows" Loading="@_loading" Size="TableSize.Middle">
    <ChildContent Context="row">
        <PropertyColumn Property="c => c.IndentName" Title="名称" />
        <PropertyColumn Property="c => c.Path" Title="路径" />
        <PropertyColumn Property="c => c.Icon" Title="图标" />
        <PropertyColumn Property="c => c.SortOrder" Title="排序" />
        <PropertyColumn Property="c => c.VisibleText" Title="可见" />
        <ActionColumn Title="操作">
            <Button Size="ButtonSize.Small" OnClick="@(() => OpenEdit(row))">编辑</Button>
            <Button Size="ButtonSize.Small" Danger="true"
                    style="margin-left: 6px;"
                    OnClick="@(() => DeleteAsync(row))">删除</Button>
        </ActionColumn>
    </ChildContent>
</Table>

<Modal Title="@_modalTitle" Visible="@_visible" OnOk="SaveAsync" OnCancel="CloseModal"
       ConfirmLoading="@_saving" DestroyOnClose>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">名称</label>
        <Input TValue="string" @bind-Value="_model.Name" Placeholder="菜单名称" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">路径</label>
        <Input TValue="string" @bind-Value="_model.Path" Placeholder="/services" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">图标</label>
        <Input TValue="string" @bind-Value="_model.Icon" Placeholder="dashboard" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">父级菜单</label>
        <select class="ant-input" style="width: 100%; padding: 6px;"
                @onchange="e => _model.ParentId = string.IsNullOrEmpty(e.Value?.ToString()) ? (Guid?)null : Guid.Parse(e.Value.ToString())">
            <option value="">-- 无（顶级菜单） --</option>
            @foreach (var m in _parentOptions)
            {
                <option value="@m.Id" selected="@(_model.ParentId == m.Id)">
                    @m.Name
                </option>
            }
        </select>
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">排序</label>
        <Input TValue="int" @bind-Value="_model.SortOrder" />
    </div>
    <div style="margin-bottom: 12px;">
        <label style="display: block; margin-bottom: 4px; font-weight: 500;">可见</label>
        <Switch @bind-Checked="_model.Visible" />
    </div>
</Modal>

@code {
    private List<MenuRow> _rows = new();
    private List<AppMenu> _parentOptions = new();
    private bool _loading = true;
    private bool _visible = false;
    private bool _saving = false;
    private bool _isEdit = false;
    private string _modalTitle = "新建菜单";
    private MenuModel _model = new MenuModel();
    private Guid? _editingId;

    protected override async Task OnInitializedAsync()
    {
        await LoadAsync();
    }

    private async Task LoadAsync()
    {
        _loading = true;
        using var db = DbFactory.CreateDbContext();
        var all = await db.AppMenus.OrderBy(m => m.SortOrder).ToListAsync();
        _rows = Flatten(all, null, 0, "");
        _parentOptions = all.Where(m => m.ParentId == null).ToList();
        _loading = false;
    }

    private List<MenuRow> Flatten(List<AppMenu> all, Guid? parentId, int level, string prefix)
    {
        var result = new List<MenuRow>();
        foreach (var m in all.Where(x => x.ParentId == parentId).OrderBy(x => x.SortOrder))
        {
            result.Add(new MenuRow
            {
                Id = m.Id,
                IndentName = prefix + (level > 0 ? "├─ " : "") + m.Name,
                Name = m.Name,
                Path = m.Path ?? "",
                Icon = m.Icon ?? "",
                SortOrder = m.SortOrder,
                Visible = m.Visible,
                VisibleText = m.Visible ? "是" : "否",
                ParentId = m.ParentId
            });
            result.AddRange(Flatten(all, m.Id, level + 1, prefix + "  "));
        }
        return result;
    }

    private void OpenCreate()
    {
        _isEdit = false;
        _editingId = null;
        _modalTitle = "新建菜单";
        _model = new MenuModel { SortOrder = 0, Visible = true };
        _visible = true;
    }

    private void OpenEdit(MenuRow row)
    {
        _isEdit = true;
        _editingId = row.Id;
        _modalTitle = "编辑菜单";
        _model = new MenuModel
        {
            Name = row.Name,
            Path = row.Path,
            Icon = row.Icon,
            SortOrder = row.SortOrder,
            Visible = row.Visible,
            ParentId = row.ParentId
        };
        _visible = true;
    }

    private void CloseModal()
    {
        _visible = false;
    }

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_model.Name)) return;

        _saving = true;
        try
        {
            using var db = DbFactory.CreateDbContext();
            if (_isEdit && _editingId.HasValue)
            {
                var menu = await db.AppMenus.FirstOrDefaultAsync(m => m.Id == _editingId.Value);
                if (menu == null) return;

                menu.Name = _model.Name;
                menu.Path = _model.Path;
                menu.Icon = _model.Icon;
                menu.SortOrder = _model.SortOrder;
                menu.Visible = _model.Visible;
                menu.ParentId = _model.ParentId;
            }
            else
            {
                db.AppMenus.Add(new AppMenu
                {
                    Name = _model.Name,
                    Path = _model.Path,
                    Icon = _model.Icon,
                    SortOrder = _model.SortOrder,
                    Visible = _model.Visible,
                    ParentId = _model.ParentId
                });
            }
            await db.SaveChangesAsync();
            _visible = false;
            await LoadAsync();
        }
        finally
        {
            _saving = false;
        }
    }

    private async Task DeleteAsync(MenuRow row)
    {
        using var db = DbFactory.CreateDbContext();
        var menu = await db.AppMenus.FirstOrDefaultAsync(m => m.Id == row.Id);
        if (menu != null)
        {
            db.AppMenus.Remove(menu);
            await db.SaveChangesAsync();
        }
        await LoadAsync();
    }

    public class MenuRow
    {
        public Guid Id { get; set; }
        public string IndentName { get; set; }
        public string Name { get; set; }
        public string Path { get; set; }
        public string Icon { get; set; }
        public int SortOrder { get; set; }
        public bool Visible { get; set; }
        public string VisibleText { get; set; }
        public Guid? ParentId { get; set; }
    }

    public class MenuModel
    {
        public string Name { get; set; }
        public string Path { get; set; }
        public string Icon { get; set; }
        public Guid? ParentId { get; set; }
        public int SortOrder { get; set; }
        public bool Visible { get; set; } = true;
    }
}
'@

# ---------- 4. 清理并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建仍然失败，请查看上面的错误信息"
}

# ---------- 5. 提交推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "fix(web): wrap table columns in ChildContent Context for ActionColumn row access"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3