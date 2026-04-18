Set-StrictMode -Version Latest

# ------------------------------------------------------------
# 作用：
# 1. 检查当前 Windows 环境是否适合这个 Skill 的 demo / prod 流程。
# 2. 检查 local.env、输出目录、私有知识文件和命令可用性。
# 3. 检查 PowerShell 执行策略是否存在明显风险。
#
# 说明：
# - 这个脚本不会执行 SQL。
# - 它只负责告诉你：当前是不是可以进入下一步。
# ------------------------------------------------------------

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir
$EnvFile = Join-Path $RootDir "config\local.env"
$OutputRoot = Join-Path $RootDir "outputs"
$LogDir = Join-Path $OutputRoot "logs"
$AuditDir = Join-Path $OutputRoot "audit"
$SessionCardDir = Join-Path $OutputRoot "session_table_cards"
$ReportFile = Join-Path $LogDir "preflight_windows.txt"
$PrivateDir = Join-Path $RootDir "private_knowledge"
$PrivateTableCardDir = Join-Path $PrivateDir "table_cards"

foreach ($path in @(
    (Join-Path $OutputRoot "sql"),
    $LogDir,
    (Join-Path $OutputRoot "result"),
    $AuditDir,
    $SessionCardDir
)) {
    New-Item -ItemType Directory -Path $path -Force | Out-Null
}

function Read-EnvFile {
    param([string]$Path)

    $map = @{}
    if (-not (Test-Path $Path)) {
        return $map
    }

    foreach ($line in Get-Content -Path $Path -Encoding UTF8) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        if ($trimmed.StartsWith("#")) { continue }

        if ($trimmed -match "^(?<key>[^=]+)=(?<value>.*)$") {
            $map[$matches["key"].Trim()] = $matches["value"].Trim()
        }
    }

    return $map
}

function Get-ConfigValue {
    param(
        [hashtable]$Map,
        [string]$Key,
        [string]$DefaultValue
    )

    if ($Map.ContainsKey($Key) -and -not [string]::IsNullOrWhiteSpace($Map[$Key])) {
        return $Map[$Key]
    }

    return $DefaultValue
}

function ConvertTo-BoolString {
    param([string]$Value)

    switch -Regex ($Value) {
        '^(1|true|yes|on)$' { return "true" }
        default { return "false" }
    }
}

function Add-Line {
    param([System.Collections.Generic.List[string]]$List, [string]$Text)
    $null = $List.Add($Text)
}

function Add-Warning {
    param([System.Collections.Generic.List[string]]$List, [string]$Text)
    $null = $List.Add($Text)
}

function Add-Blocker {
    param([System.Collections.Generic.List[string]]$List, [string]$Text)
    $null = $List.Add($Text)
}

function Check-Command {
    param(
        [System.Collections.Generic.List[string]]$Lines,
        [System.Collections.Generic.List[string]]$Warnings,
        [System.Collections.Generic.List[string]]$Blockers,
        [string]$Label,
        [string]$CommandName,
        [bool]$Required
    )

    try {
        $cmd = Get-Command $CommandName -ErrorAction Stop
        Add-Line -List $Lines -Text "[OK] $Label : $CommandName -> $($cmd.Source)"
    }
    catch {
        if ($Required) {
            Add-Blocker -List $Blockers -Text "$Label 缺失：$CommandName"
            Add-Line -List $Lines -Text "[BLOCK] $Label : 没有找到命令 $CommandName"
        }
        else {
            Add-Warning -List $Warnings -Text "$Label 缺失：$CommandName"
            Add-Line -List $Lines -Text "[WARN] $Label : 没有找到命令 $CommandName"
        }
    }
}

$EnvMap = Read-EnvFile -Path $EnvFile

$DemoMode = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "DEMO_MODE" -DefaultValue "true")
$ExecutionEnabled = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "EXECUTION_ENABLED" -DefaultValue "false")
$RequirePartitionFilter = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "REQUIRE_PARTITION_FILTER" -DefaultValue "true")
$AllowSensitiveFields = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "ALLOW_SENSITIVE_FIELDS" -DefaultValue "false")
$DefaultDetailLimit = Get-ConfigValue -Map $EnvMap -Key "DEFAULT_DETAIL_LIMIT" -DefaultValue "200"
$MaxExportRows = Get-ConfigValue -Map $EnvMap -Key "MAX_EXPORT_ROWS" -DefaultValue "100000"

$JavaBin = Get-ConfigValue -Map $EnvMap -Key "JAVA_BIN" -DefaultValue "java"
$NcsBin = Get-ConfigValue -Map $EnvMap -Key "NCS_BIN" -DefaultValue "ncs"
$OdpsWrapper = Get-ConfigValue -Map $EnvMap -Key "ODPS_WRAPPER" -DefaultValue ""
$OdpscmdBin = Get-ConfigValue -Map $EnvMap -Key "ODPSCMD_BIN" -DefaultValue "odpscmd"
$OdpsExecMode = Get-ConfigValue -Map $EnvMap -Key "ODPS_EXEC_MODE" -DefaultValue "file"
$OdpsConfig = Get-ConfigValue -Map $EnvMap -Key "ODPS_CONFIG" -DefaultValue ""
$OdpsProject = Get-ConfigValue -Map $EnvMap -Key "ODPS_PROJECT" -DefaultValue ""
$OdpsEndpoint = Get-ConfigValue -Map $EnvMap -Key "ODPS_ENDPOINT" -DefaultValue ""

$CurrentMode = "demo-preview"
if ($DemoMode -eq "false" -and $ExecutionEnabled -eq "false") {
    $CurrentMode = "prod-preview"
}
elseif ($DemoMode -eq "false" -and $ExecutionEnabled -eq "true") {
    $CurrentMode = "prod-exec"
}

$PrivateIndexFile = Join-Path $PrivateDir "TABLE_INDEX.private.md"
$PrivateMetricFile = Join-Path $PrivateDir "METRIC_REGISTRY.private.md"
$PrivatePolicyFile = Join-Path $PrivateDir "SENSITIVE_FIELD_POLICY.private.md"
$PrivateTableCardCount = 0
if (Test-Path $PrivateTableCardDir) {
    $PrivateTableCardCount = @(Get-ChildItem -Path $PrivateTableCardDir -Filter "*.private.md" -File).Count
}

$Lines = New-Object System.Collections.Generic.List[string]
$Warnings = New-Object System.Collections.Generic.List[string]
$Blockers = New-Object System.Collections.Generic.List[string]

$WriteCheckOk = $false
try {
    $WriteTestFile = Join-Path $AuditDir ".preflight_write_test"
    "" | Set-Content -Path $WriteTestFile -Encoding UTF8
    Remove-Item -Path $WriteTestFile -Force
    $WriteCheckOk = $true
}
catch {
    Add-Blocker -List $Blockers -Text "outputs/audit 不可写"
}

Add-Line -List $Lines -Text "=================================================="
Add-Line -List $Lines -Text "Preflight Report (Windows)"
Add-Line -List $Lines -Text "=================================================="
Add-Line -List $Lines -Text "仓库根目录: $RootDir"
Add-Line -List $Lines -Text "配置文件: $EnvFile"
Add-Line -List $Lines -Text "生成时间: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Line -List $Lines -Text ""

Add-Line -List $Lines -Text "[当前模式]"
Add-Line -List $Lines -Text "CURRENT_MODE=$CurrentMode"
Add-Line -List $Lines -Text "DEMO_MODE=$DemoMode"
Add-Line -List $Lines -Text "EXECUTION_ENABLED=$ExecutionEnabled"
Add-Line -List $Lines -Text "REQUIRE_PARTITION_FILTER=$RequirePartitionFilter"
Add-Line -List $Lines -Text "ALLOW_SENSITIVE_FIELDS=$AllowSensitiveFields"
Add-Line -List $Lines -Text "DEFAULT_DETAIL_LIMIT=$DefaultDetailLimit"
Add-Line -List $Lines -Text "MAX_EXPORT_ROWS=$MaxExportRows"
Add-Line -List $Lines -Text ""

Add-Line -List $Lines -Text "[基础环境]"
Add-Line -List $Lines -Text "PowerShell 版本: $($PSVersionTable.PSVersion)"
Add-Line -List $Lines -Text "执行策略: $(Get-ExecutionPolicy)"
Add-Line -List $Lines -Text "当前用户: $env:USERNAME"
Add-Line -List $Lines -Text "计算机名: $env:COMPUTERNAME"
Add-Line -List $Lines -Text ""

Add-Line -List $Lines -Text "[配置文件检查]"
if (Test-Path $EnvFile) {
    Add-Line -List $Lines -Text "[OK] 已找到 config/local.env"
}
else {
    Add-Warning -List $Warnings -Text "没有找到 config/local.env，当前只能按演示模式使用"
    Add-Line -List $Lines -Text "[WARN] 没有找到 config/local.env，脚本将按安全默认值理解为 demo 模式"
}
Add-Line -List $Lines -Text "JAVA_BIN=$JavaBin"
Add-Line -List $Lines -Text "NCS_BIN=$NcsBin"
Add-Line -List $Lines -Text "ODPS_WRAPPER=$OdpsWrapper"
Add-Line -List $Lines -Text "ODPSCMD_BIN=$OdpscmdBin"
Add-Line -List $Lines -Text "ODPS_EXEC_MODE=$OdpsExecMode"
Add-Line -List $Lines -Text "ODPS_CONFIG=$OdpsConfig"
Add-Line -List $Lines -Text "ODPS_PROJECT=$OdpsProject"
Add-Line -List $Lines -Text "ODPS_ENDPOINT=$OdpsEndpoint"
Add-Line -List $Lines -Text ""

Add-Line -List $Lines -Text "[目录检查]"
foreach ($dirItem in @(
    (Join-Path $RootDir "docs"),
    (Join-Path $RootDir "scripts"),
    (Join-Path $RootDir "templates"),
    $OutputRoot,
    (Join-Path $OutputRoot "sql"),
    $LogDir,
    (Join-Path $OutputRoot "result"),
    $AuditDir,
    $SessionCardDir
)) {
    if (Test-Path $dirItem) {
        Add-Line -List $Lines -Text "[OK] 目录存在: $dirItem"
    }
    else {
        Add-Warning -List $Warnings -Text "目录不存在：$dirItem"
        Add-Line -List $Lines -Text "[WARN] 目录不存在: $dirItem"
    }
}
if ($WriteCheckOk) {
    Add-Line -List $Lines -Text "[OK] outputs/audit 可写"
}
else {
    Add-Line -List $Lines -Text "[BLOCK] outputs/audit 不可写"
}
Add-Line -List $Lines -Text ""

Add-Line -List $Lines -Text "[公开规则文件检查]"
foreach ($fileItem in @(
    (Join-Path $RootDir "SKILL.md"),
    (Join-Path $RootDir "docs\SAFE_GUARDRAILS.md"),
    (Join-Path $RootDir "docs\SENSITIVE_FIELD_POLICY.md"),
    (Join-Path $RootDir "docs\REQUEST_CHECKLIST.md"),
    (Join-Path $RootDir "docs\TABLE_INDEX.md"),
    (Join-Path $RootDir "docs\METRIC_REGISTRY.md")
)) {
    if (Test-Path $fileItem) {
        Add-Line -List $Lines -Text "[OK] 文件存在: $fileItem"
    }
    else {
        Add-Blocker -List $Blockers -Text "缺少公开规则文件：$fileItem"
        Add-Line -List $Lines -Text "[BLOCK] 文件缺失: $fileItem"
    }
}
Add-Line -List $Lines -Text ""

$PrivateRequiredForExec = $CurrentMode -eq "prod-exec"

Add-Line -List $Lines -Text "[私有知识检查]"
if (Test-Path $PrivateIndexFile) {
    Add-Line -List $Lines -Text "[OK] 已找到真实表索引: $PrivateIndexFile"
}
else {
    if ($PrivateRequiredForExec) {
        Add-Blocker -List $Blockers -Text "缺少真实表索引"
    }
    else {
        Add-Warning -List $Warnings -Text "未找到真实表索引，当前只能做 demo 或 preview"
    }
    Add-Line -List $Lines -Text "[WARN] 未找到真实表索引: $PrivateIndexFile"
}

if (Test-Path $PrivateMetricFile) {
    Add-Line -List $Lines -Text "[OK] 已找到真实指标注册表: $PrivateMetricFile"
}
else {
    if ($PrivateRequiredForExec) {
        Add-Blocker -List $Blockers -Text "缺少真实指标注册表"
    }
    else {
        Add-Warning -List $Warnings -Text "未找到真实指标注册表，当前只能做 demo 或 preview"
    }
    Add-Line -List $Lines -Text "[WARN] 未找到真实指标注册表: $PrivateMetricFile"
}

if (Test-Path $PrivatePolicyFile) {
    Add-Line -List $Lines -Text "[OK] 已找到真实敏感字段策略: $PrivatePolicyFile"
}
else {
    if ($PrivateRequiredForExec) {
        Add-Blocker -List $Blockers -Text "缺少真实敏感字段策略"
    }
    else {
        Add-Warning -List $Warnings -Text "未找到真实敏感字段策略，当前只能做 demo 或 preview"
    }
    Add-Line -List $Lines -Text "[WARN] 未找到真实敏感字段策略: $PrivatePolicyFile"
}

Add-Line -List $Lines -Text "[INFO] 真实表卡数量: $PrivateTableCardCount"
if ($PrivateTableCardCount -gt 0) {
    Add-Line -List $Lines -Text "[OK] private_knowledge/table_cards 中已存在真实表卡"
}
else {
    if ($PrivateRequiredForExec) {
        Add-Blocker -List $Blockers -Text "至少需要一张真实表卡"
    }
    else {
        Add-Warning -List $Warnings -Text "还没有真实表卡，当前只能做 demo 或 preview"
    }
    Add-Line -List $Lines -Text "[WARN] private_knowledge/table_cards 中还没有真实表卡"
}
Add-Line -List $Lines -Text ""

$CommandRequiredForExec = $CurrentMode -eq "prod-exec"

Add-Line -List $Lines -Text "[命令检查]"
Check-Command -Lines $Lines -Warnings $Warnings -Blockers $Blockers -Label "Java" -CommandName $JavaBin -Required $CommandRequiredForExec
Check-Command -Lines $Lines -Warnings $Warnings -Blockers $Blockers -Label "NCS" -CommandName $NcsBin -Required $false
if (-not [string]::IsNullOrWhiteSpace($OdpsWrapper)) {
    Check-Command -Lines $Lines -Warnings $Warnings -Blockers $Blockers -Label "ODPS 包装命令" -CommandName $OdpsWrapper -Required $CommandRequiredForExec
}
if (Test-Path $OdpscmdBin) {
    Add-Line -List $Lines -Text "[OK] ODPSCMD 路径存在: $OdpscmdBin"
}
else {
    Check-Command -Lines $Lines -Warnings $Warnings -Blockers $Blockers -Label "ODPSCMD" -CommandName $OdpscmdBin -Required $CommandRequiredForExec
}
Add-Line -List $Lines -Text ""

Add-Line -List $Lines -Text "[PowerShell 专项检查]"
$policy = Get-ExecutionPolicy
if ($policy -in @("Restricted", "AllSigned")) {
    Add-Warning -List $Warnings -Text "当前执行策略可能拦截本地脚本，建议让维护者按公司规范评估是否切到 RemoteSigned"
    Add-Line -List $Lines -Text "[WARN] 当前执行策略可能拦截本地脚本。"
}
else {
    Add-Line -List $Lines -Text "[OK] 当前执行策略通常允许本地脚本执行。"
}
Add-Line -List $Lines -Text ""

Add-Line -List $Lines -Text "[结论]"
switch ($CurrentMode) {
    "demo-preview" { Add-Line -List $Lines -Text "当前是演示模式：默认只允许提需求、读规则、生成 SQL 草稿和自检。" }
    "prod-preview" { Add-Line -List $Lines -Text "当前是生产预览模式：可以做 preview / dry-run，但不会真实执行。" }
    "prod-exec" { Add-Line -List $Lines -Text "当前请求的是生产执行模式：只有所有阻断项都清空时才允许真实执行。" }
}

if ($Blockers.Count -gt 0) {
    Add-Line -List $Lines -Text ""
    Add-Line -List $Lines -Text "[阻断项]"
    foreach ($item in $Blockers) {
        Add-Line -List $Lines -Text "- $item"
    }
}

if ($Warnings.Count -gt 0) {
    Add-Line -List $Lines -Text ""
    Add-Line -List $Lines -Text "[提醒项]"
    foreach ($item in $Warnings) {
        Add-Line -List $Lines -Text "- $item"
    }
}

Add-Line -List $Lines -Text "=================================================="

$Lines | ForEach-Object { Write-Host $_ }
$Lines | Set-Content -Path $ReportFile -Encoding UTF8

Write-Host ""
Write-Host "检查报告已保存到: $ReportFile"

if ($Blockers.Count -gt 0) {
    exit 1
}

exit 0
