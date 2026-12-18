# ============================================================
# 添加数据点表单增加 BitOffset 输入，仅 Bool 类型可填（0-15）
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

# ---------- 重写 ServiceDetail.razor ----------
Write-File "ModbusPlatform.Web/Pages/ServiceDetail.razor" @'
@page "/services/detail/{Id:guid}"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager
@inject ITagValueStore TagStore
@inject NavigationManager Nav
@implements IDisposable

<PageTitle>@(_service?.Name ?? "服务详情")</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <rect x="3" y="4" width="18" height="16" rx="2"/>
                        <line x1="3" y1="10" x2="21" y2="10"/>
                        <line x1="9" y1="10" x2="9" y2="20"/>
                    </svg>
                </span>
                @(_service?.Name ?? "服务详情")
            </h5>
            @if (_service != null)
            {
                <span class="ref-tag @(_running ? "ref-tag-info" : "ref-tag-default")">
                    @(_running ? "正常" : "已停止")
                </span>
                <span class="ref-tag ref-tag-default">
                    @(string.IsNullOrWhiteSpace(_service.Category) ? "未分类" : _service.Category)
                </span>
            }
        </div>

        <div class="ref-toolbar-right">
            @if (_service != null)
            {
                @if (_running)
                {
                    <button class="ref-btn" @onclick="StopAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                            <circle cx="12" cy="12" r="10"/>
                            <line x1="8" y1="12" x2="16" y2="12"/>
                        </svg>
                        停止服务
                    </button>
                }
                else
                {
                    <button class="ref-btn" @onclick="StartAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                            <polygon points="5 3 19 12 5 21 5 3"/>
                        </svg>
                        启动服务
                    </button>
                }
                <a class="ref-btn" href="@($"/services/edit/{_service.Id}")">
                    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                        <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                    </svg>
                    编辑服务
                </a>
            }
            <a class="ref-btn" href="/services">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <line x1="19" y1="12" x2="5" y2="12"/>
                    <polyline points="12 19 5 12 12 5"/>
                </svg>
                返回列表
            </a>
        </div>
    </div>

    @if (_service == null)
    {
        <div class="text-muted py-4 text-center">加载中...</div>
    }
    else
    {
        <div class="ref-info-grid">
            <div><span class="label">角色：</span><span class="value">@_service.Role</span></div>
            <div><span class="label">数据分类：</span><span class="value">@(string.IsNullOrWhiteSpace(_service.Category) ? "未分类" : _service.Category)</span></div>
            <div><span class="label">传输方式：</span><span class="value">Modbus @_service.TransportType</span></div>
            <div><span class="label">站号(UnitId)：</span><span class="value">@_service.UnitId</span></div>
            <div><span class="label">端点：</span><span class="value">@FormatEndpoint(_service)</span></div>
        </div>

        <div class="ref-toolbar" style="margin-bottom: 10px;">
            <div class="ref-toolbar-left">
                <h6 class="mb-0 fw-semibold" style="font-size: 14px;">数据点列表（共 @(_service.DataPoints?.Count ?? 0) 个）</h6>
            </div>
            <div class="ref-toolbar-right">
                <select class="ref-select" @bind="_selectedCategory">
                    <option value="">全部分类</option>
                    @foreach (var cat in _categories)
                    {
                        <option value="@cat">@cat</option>
                    }
                </select>
                <input class="ref-search-input" placeholder="搜索点位名称..." @bind="_keyword" @bind:event="oninput" />
                <button class="ref-btn" @onclick="ApplyFilter">查询</button>
            </div>
        </div>

        <div class="ref-table-wrap">
            <table class="ref-table">
                <thead>
                    <tr>
                        <th style="width: 60px;">序号</th>
                        <th>名称</th>
                        <th>数据分类</th>
                        <th>寄存器类型</th>
                        <th style="width: 115px;">寄存器地址(AMS)</th>
                        <th style="width: 85px;">单位/位</th>
                        <th>数据类型</th>
                        <th style="width: 90px;">当前值</th>
                        <th style="width: 85px;">状态</th>
                        <th style="width: 230px;">操作</th>
                    </tr>
                </thead>
                <tbody>
                    @if (_filteredPoints == null || !_filteredPoints.Any())
                    {
                        <tr>
                            <td colspan="10" class="text-muted" style="padding: 28px;">暂无数据点，请在下方添加</td>
                        </tr>
                    }
                    else
                    {
                        var idx = 0;
                        foreach (var dp in _filteredPoints)
                        {
                            idx++;
                            <tr>
                                <td>@idx</td>
                                <td style="font-weight: 500;">@dp.Name</td>
                                <td>
                                    <span class="ref-tag ref-tag-default">@(string.IsNullOrWhiteSpace(dp.Category) ? "未分类" : dp.Category)</span>
                                </td>
                                <td>@dp.RegisterType</td>
                                <td>@dp.Address</td>
                                <td>
                                    @if (!string.IsNullOrWhiteSpace(dp.UnitName))
                                    {
                                        <span>@dp.UnitName</span>
                                    }
                                    @if (dp.DataType == ModbusDataType.Bool)
                                    {
                                        <span class="text-muted ms-1">位@(dp.BitOffset)</span>
                                    }
                                    @if (string.IsNullOrWhiteSpace(dp.UnitName) && dp.DataType != ModbusDataType.Bool)
                                    {
                                        <span class="text-muted">-</span>
                                    }
                                </td>
                                <td>@dp.DataType</td>
                                <td style="font-weight: 600; color: #1677ff;">@GetCurrentValue(dp)</td>
                                <td>
                                    @if (_running)
                                    {
                                        <span class="ref-tag ref-tag-info">正常</span>
                                    }
                                    else
                                    {
                                        <span class="ref-tag ref-tag-default">已停止</span>
                                    }
                                </td>
                                <td>
                                    <div class="ref-actions">
                                        @if (CanWrite(dp))
                                        {
                                            <div class="ref-inline-write">
                                                @if (dp.DataType == ModbusDataType.Bool)
                                                {
                                                    <select class="form-select form-select-sm"
                                                            style="width: 76px; height: 28px; padding: 2px 6px; font-size: 12px;"
                                                            value="@GetWriteInput(dp.Id)"
                                                            @onchange="e => SetWriteInput(dp.Id, e.Value?.ToString())">
                                                        <option value="0">0</option>
                                                        <option value="1">1</option>
                                                    </select>
                                                }
                                                else
                                                {
                                                    <input type="number"
                                                           value="@GetWriteInput(dp.Id)"
                                                           @onchange="e => SetWriteInput(dp.Id, e.Value?.ToString())" />
                                                }
                                                <button class="ref-btn ref-btn-primary"
                                                        style="height: 28px; padding: 0 8px; font-size: 12px;"
                                                        @onclick="() => WriteAsync(dp)">
                                                    <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                        <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                                        <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                                    </svg>
                                                    写入
                                                </button>
                                            </div>
                                        }
                                        <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteDataPointAsync(dp)">
                                            <svg width="16" height="16" class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                <polyline points="3 6 5 6 21 6"/>
                                                <path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>
                                                <path d="M10 11v6"/><path d="M14 11v6"/>
                                                <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/>
                                            </svg>
                                        </button>
                                    </div>
                                </td>
                            </tr>
                        }
                    }
                </tbody>
            </table>
        </div>

        <div class="ref-form-panel">
            <div class="ref-form-title">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="#1677ff" stroke-width="2">
                    <line x1="12" y1="5" x2="12" y2="19"/>
                    <line x1="5" y1="12" x2="19" y2="12"/>
                </svg>
                添加数据点
            </div>

            <div class="d-flex flex-wrap gap-2 align-items-center">
                <input class="form-control form-control-sm"
                       style="width: 180px;"
                       placeholder="名称，如 1#直流母排电压"
                       @bind="_newDpName" />

                <select class="form-select form-select-sm" style="width: 140px;" @bind="_newDpCategory">
                    @foreach (var cat in _categories)
                    {
                        <option value="@cat">@cat</option>
                    }
                    <option value="__NEW__">+ 新建分类...</option>
                </select>

                <select class="form-select form-select-sm" style="width: 165px;" @bind="_newDpRegisterType">
                    @foreach (ModbusRegisterType t in Enum.GetValues(typeof(ModbusRegisterType)))
                    {
                        <option value="@t">@t</option>
                    }
                </select>

                <input type="number"
                       class="form-control form-control-sm"
                       style="width: 150px;"
                       placeholder="地址(如 40004)"
                       @bind="_newDpAddress" />

                <select class="form-select form-select-sm" style="width: 120px;" @bind="_newDpDataType">
                    @foreach (ModbusDataType t in Enum.GetValues(typeof(ModbusDataType)))
                    {
                        <option value="@t">@t</option>
                    }
                </select>

                <input type="number"
                       class="form-control form-control-sm"
                       style="width: 110px;"
                       min="0" max="15"
                       placeholder="位偏移(0-15)"
                       disabled="@(_newDpDataType != ModbusDataType.Bool)"
                       title="@(_newDpDataType == ModbusDataType.Bool ? "Bool 在 16 位寄存器中的位偏移" : "仅 Bool 类型需要填写")"
                       @bind="_newDpBitOffset" />

                <button class="ref-btn ref-btn-primary" @onclick="AddDataPointAsync">
                    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5">
                        <line x1="12" y1="5" x2="12" y2="19"/>
                        <line x1="5" y1="12" x2="19" y2="12"/>
                    </svg>
                    添加
                </button>
            </div>

            @if (_newDpDataType == ModbusDataType.Bool)
            {
                <div class="text-muted small mt-2">
                    提示：Bool 类型会占用同一寄存器的一个位（0–15），例如地址 40004、位偏移 0 表示读取 40004 寄存器的第 0 位。
                </div>
            }

            @if (_newDpCategory == "__NEW__")
            {
                <div class="d-flex gap-2 mt-2">
                    <input class="form-control form-control-sm"
                           style="width: 260px;"
                           placeholder="输入新分类名称，例如：上舱"
                           @bind="_customCategory" />
                </div>
            }
        </div>
    }
</div>

@code {
    [Parameter] public Guid Id { get; set; }

    private ModbusService _service;
    private bool _running;

    private List<ModbusDataPoint> _filteredPoints = new();
    private List<string> _categories = new();
    private string _selectedCategory = "";
    private string _keyword = "";

    private string _newDpName;
    private string _newDpCategory = "";
    private string _customCategory;
    private ModbusRegisterType _newDpRegisterType = ModbusRegisterType.HoldingRegister;
    private ushort _newDpAddress;
    private ModbusDataType _newDpDataType = ModbusDataType.UInt16;
    private int _newDpBitOffset = 0;

    private readonly Dictionary<Guid, string> _writeInputs = new Dictionary<Guid, string>();
    private System.Threading.Timer _timer;

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();

        _timer = new System.Threading.Timer(_ => InvokeAsync(() =>
        {
            StateHasChanged();
        }), null, 1000, 1000);
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _service = await db.ModbusServices
            .Include(s => s.DataPoints)
            .AsSplitQuery()
            .FirstOrDefaultAsync(s => s.Id == Id);

        _running = RuntimeManager.IsRunning(Id);

        var cats = new List<string>();
        if (_service != null)
        {
            if (!string.IsNullOrWhiteSpace(_service.Category) && _service.Category != "未分类")
                cats.Add(_service.Category);

            if (_service.DataPoints != null)
            {
                cats.AddRange(_service.DataPoints.Select(d =>
                    string.IsNullOrWhiteSpace(d.Category) ? "未分类" : d.Category));
            }
        }

        if (!cats.Contains("未分类"))
            cats.Add("未分类");

        _categories = cats.Distinct().OrderBy(x => x == "未分类" ? "ZZZ" : x).ToList();

        if (string.IsNullOrWhiteSpace(_selectedCategory) || !_categories.Contains(_selectedCategory))
            _selectedCategory = "";

        if (string.IsNullOrWhiteSpace(_newDpCategory) || _newDpCategory == "__NEW__")
        {
            if (!string.IsNullOrWhiteSpace(_selectedCategory))
                _newDpCategory = _selectedCategory;
            else
                _newDpCategory = _categories.FirstOrDefault() ?? "未分类";
        }
        else if (!_categories.Contains(_newDpCategory))
        {
            _newDpCategory = _categories.FirstOrDefault() ?? "未分类";
        }

        ApplyFilter();
    }

    private bool CanWrite(ModbusDataPoint dp)
    {
        if (_service == null || _service.Role != ModbusRole.Server || dp.ReadOnly)
            return false;

        if (dp.RegisterType != ModbusRegisterType.HoldingRegister && dp.RegisterType != ModbusRegisterType.Coil)
            return false;

        if (dp.RegisterType == ModbusRegisterType.Coil)
            return dp.DataType == ModbusDataType.Bool;

        return dp.DataType == ModbusDataType.UInt16
            || dp.DataType == ModbusDataType.Int16
            || dp.DataType == ModbusDataType.Bool;
    }

    private void ApplyFilter()
    {
        if (_service?.DataPoints == null)
        {
            _filteredPoints = new List<ModbusDataPoint>();
            return;
        }

        IEnumerable<ModbusDataPoint> q = _service.DataPoints;

        if (!string.IsNullOrWhiteSpace(_selectedCategory))
        {
            q = q.Where(d =>
            {
                var cat = string.IsNullOrWhiteSpace(d.Category) ? "未分类" : d.Category;
                return cat.Equals(_selectedCategory, StringComparison.OrdinalIgnoreCase);
            });
        }

        if (!string.IsNullOrWhiteSpace(_keyword))
        {
            var kw = _keyword.Trim();
            q = q.Where(d =>
                (d.Name?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (d.Category?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false));
        }

        _filteredPoints = q.OrderBy(d => d.Address).ThenBy(d => d.BitOffset).ToList();
    }

    private string FormatEndpoint(ModbusService s)
    {
        if (s.TransportType == ModbusTransportType.Rtu)
            return $"{s.SerialPortName ?? "?"} @ {s.BaudRate ?? 9600}";
        return $"{s.Host ?? "0.0.0.0"}:{s.Port ?? 502}";
    }

    private string GetCurrentValue(ModbusDataPoint dp)
    {
        if (TagStore.TryGet(dp.Id, out var v) && v != null)
        {
            if (v is bool b)
                return b ? "1" : "0";
            return v.ToString();
        }
        return "(未采集)";
    }

    private string GetWriteInput(Guid dpId)
    {
        if (!_writeInputs.TryGetValue(dpId, out var v))
        {
            v = "0";
            _writeInputs[dpId] = v;
        }
        return v;
    }

    private void SetWriteInput(Guid dpId, string v)
    {
        _writeInputs[dpId] = v ?? "";
    }

    private async Task WriteAsync(ModbusDataPoint dp)
    {
        var raw = GetWriteInput(dp.Id);

        if (dp.DataType == ModbusDataType.Bool)
        {
            bool boolVal = raw == "1" || string.Equals(raw, "true", StringComparison.OrdinalIgnoreCase);

            bool ok;
            if (dp.RegisterType == ModbusRegisterType.Coil)
                ok = RuntimeManager.TryWriteServerCoil(Id, _service.UnitId, dp.Address, boolVal);
            else
                ok = RuntimeManager.TryWriteServerHoldingBit(Id, _service.UnitId, dp.Address, dp.BitOffset, boolVal);

            if (ok)
                TagStore.Set(dp.Id, boolVal);
            else
                System.Console.WriteLine("[ServiceDetail] Bool 写入失败（服务未运行）");
        }
        else
        {
            if (!ushort.TryParse(raw, out var value))
                return;

            var ok = RuntimeManager.TryWriteServerHoldingRegister(Id, _service.UnitId, dp.Address, value);
            if (ok)
            {
                if (dp.DataType == ModbusDataType.UInt16)
                    TagStore.Set(dp.Id, (double)value * dp.Scale + dp.Offset);
                else if (dp.DataType == ModbusDataType.Int16)
                    TagStore.Set(dp.Id, (double)unchecked((short)value) * dp.Scale + dp.Offset);
            }
            else
            {
                System.Console.WriteLine("[ServiceDetail] 写入失败（服务未运行）");
            }
        }

        await Task.CompletedTask;
        StateHasChanged();
    }

    private async Task StartAsync()
    {
        try { await RuntimeManager.StartAsync(Id); }
        catch (Exception ex) { System.Console.WriteLine($"Start failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task StopAsync()
    {
        try { await RuntimeManager.StopAsync(Id); }
        catch (Exception ex) { System.Console.WriteLine($"Stop failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task AddDataPointAsync()
    {
        if (string.IsNullOrWhiteSpace(_newDpName)) return;

        string category;
        if (_newDpCategory == "__NEW__")
            category = string.IsNullOrWhiteSpace(_customCategory) ? "未分类" : _customCategory.Trim();
        else
            category = string.IsNullOrWhiteSpace(_newDpCategory) ? "未分类" : _newDpCategory.Trim();

        var bitOffset = _newDpDataType == ModbusDataType.Bool ? _newDpBitOffset : 0;
        if (bitOffset < 0) bitOffset = 0;
        if (bitOffset > 15) bitOffset = 15;

        using (var db = DbFactory.CreateDbContext())
        {
            var dp = new ModbusDataPoint
            {
                ServiceId = Id,
                ModbusUnitId = null,
                Name = _newDpName.Trim(),
                Category = category,
                RegisterType = _newDpRegisterType,
                Address = _newDpAddress,
                Length = 1,
                DataType = _newDpDataType,
                BitOffset = bitOffset,
                Scale = 1,
                Offset = 0
            };

            db.ModbusDataPoints.Add(dp);
            await db.SaveChangesAsync();
        }

        if (RuntimeManager.IsRunning(Id))
        {
            await RuntimeManager.StopAsync(Id);
            await Task.Delay(200);
            await RuntimeManager.StartAsync(Id);
        }

        _newDpName = null;
        _newDpAddress = 0;
        _newDpBitOffset = 0;
        _customCategory = null;

        await ReloadAsync();
        _newDpCategory = _categories.Contains(category) ? category : (_categories.FirstOrDefault() ?? "未分类");
    }

    private async Task DeleteDataPointAsync(ModbusDataPoint dp)
    {
        using (var db = DbFactory.CreateDbContext())
        {
            var d = await db.ModbusDataPoints.FirstOrDefaultAsync(x => x.Id == dp.Id);
            if (d != null)
            {
                db.ModbusDataPoints.Remove(d);
                await db.SaveChangesAsync();
            }
        }

        if (RuntimeManager.IsRunning(Id))
        {
            await RuntimeManager.StopAsync(Id);
            await Task.Delay(200);
            await RuntimeManager.StartAsync(Id);
        }

        await ReloadAsync();
    }

    public void Dispose()
    {
        _timer?.Dispose();
    }
}
'@

# ---------- 清理缓存并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 查找 git 并提交推送 ----------
$gitExe = (Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source)
if (-not $gitExe) {
    $candidates = @(
        "C:\Program Files\Git\cmd\git.exe",
        "C:\Program Files (x86)\Git\cmd\git.exe",
        "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { $gitExe = $c; break }
    }
}

if ($gitExe) {
    Write-Host ">>> 使用 Git: $gitExe" -ForegroundColor Cyan
    & $gitExe add .
    & $gitExe commit -m "feat(web): add bit offset input for Bool datapoint creation"
    $cur = (& $gitExe branch --show-current).Trim()
    & $gitExe push origin $cur
    Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
    & $gitExe log --oneline -n 3
} else {
    Write-Host ">>> 未找到 git.exe，构建已完成，请手动提交。" -ForegroundColor Yellow
}