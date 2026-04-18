param(
    [Parameter(Mandatory = $true)]
    [string]$SqlFile,

    [switch]$Preview,

    [switch]$DryRun,

    [string]$LogFile = ""
)

Set-StrictMode -Version Latest

# ------------------------------------------------------------
# 作用：
# 1. 读取 config/local.env，并判断当前是 demo 还是 prod。
# 2. 对 SQL 做只读校验、敏感字段校验、分区 / 时间过滤校验。
# 3. 支持 Preview / DryRun。
# 4. 无论是否真实执行，都把审计信息写入 outputs/audit。
# ------------------------------------------------------------

if ($DryRun) {
    $Preview = $true
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir
$EnvFile = Join-Path $RootDir "config\local.env"
$OutputRoot = Join-Path $RootDir "outputs"
$AuditDir = Join-Path $OutputRoot "audit"
$PreflightReport = Join-Path $OutputRoot "logs\preflight_windows.txt"
$PrivateDir = Join-Path $RootDir "private_knowledge"
$PrivateTableCardDir = Join-Path $PrivateDir "table_cards"

foreach ($path in @(
    (Join-Path $OutputRoot "sql"),
    (Join-Path $OutputRoot "logs"),
    (Join-Path $OutputRoot "result"),
    $AuditDir,
    (Join-Path $OutputRoot "session_table_cards")
)) {
    New-Item -ItemType Directory -Path $path -Force | Out-Null
}

if (-not (Test-Path $SqlFile)) {
    throw "SQL 文件不存在：$SqlFile"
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

function Add-Reason {
    param([System.Collections.Generic.List[string]]$List, [string]$Text)
    $null = $List.Add($Text)
}

function Get-MarkdownFields {
    param(
        [string]$Path,
        [string]$HeadingKeyword
    )

    $fields = New-Object System.Collections.Generic.List[string]
    if (-not (Test-Path $Path)) {
        return $fields
    }

    $inSection = $false
    foreach ($line in Get-Content -Path $Path -Encoding UTF8) {
        if ($line -match '^##\s+') {
            $inSection = $line.Contains($HeadingKeyword)
            continue
        }

        if ($inSection -and $line -match '`([^`]+)`') {
            $null = $fields.Add($matches[1].ToLowerInvariant())
        }
    }

    return $fields
}

function Test-SqlHasTimeOrPartitionFilter {
    param([string]$SqlLower)

    return [regex]::IsMatch(
        $SqlLower,
        '\b(ds|dt|date|day|time|snapshot_ds|snapshot_time|order_create_time|pay_time|refund_time|register_date|effective_date)\b\s*(=|>|<|>=|<=|between|in)'
    )
}

function Test-DetailQuery {
    param([string]$SqlLower)

    if ([regex]::IsMatch($SqlLower, '\b(group\s+by|count\s*\(|sum\s*\(|avg\s*\(|min\s*\(|max\s*\()')) {
        return $false
    }

    return $true
}

$EnvMap = Read-EnvFile -Path $EnvFile

$DemoMode = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "DEMO_MODE" -DefaultValue "true")
$ExecutionEnabled = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "EXECUTION_ENABLED" -DefaultValue "false")
$RequirePartitionFilter = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "REQUIRE_PARTITION_FILTER" -DefaultValue "true")
$AllowSensitiveFields = ConvertTo-BoolString (Get-ConfigValue -Map $EnvMap -Key "ALLOW_SENSITIVE_FIELDS" -DefaultValue "false")
$DefaultDetailLimit = [int](Get-ConfigValue -Map $EnvMap -Key "DEFAULT_DETAIL_LIMIT" -DefaultValue "200")
$MaxExportRows = [int](Get-ConfigValue -Map $EnvMap -Key "MAX_EXPORT_ROWS" -DefaultValue "100000")

$JavaBin = Get-ConfigValue -Map $EnvMap -Key "JAVA_BIN" -DefaultValue "java"
$NcsBin = Get-ConfigValue -Map $EnvMap -Key "NCS_BIN" -DefaultValue "ncs"
$OdpsWrapper = Get-ConfigValue -Map $EnvMap -Key "ODPS_WRAPPER" -DefaultValue ""
$OdpscmdBin = Get-ConfigValue -Map $EnvMap -Key "ODPSCMD_BIN" -DefaultValue "odpscmd"
$OdpsExecMode = Get-ConfigValue -Map $EnvMap -Key "ODPS_EXEC_MODE" -DefaultValue "file"
$OdpsConfig = Get-ConfigValue -Map $EnvMap -Key "ODPS_CONFIG" -DefaultValue ""
$OdpsProject = Get-ConfigValue -Map $EnvMap -Key "ODPS_PROJECT" -DefaultValue ""
$OdpsEndpoint = Get-ConfigValue -Map $EnvMap -Key "ODPS_ENDPOINT" -DefaultValue ""

$RequestedMode = "demo-preview"
if ($DemoMode -eq "false") {
    if ($Preview -or $DryRun -or $ExecutionEnabled -eq "false") {
        $RequestedMode = "prod-preview"
    }
    else {
        $RequestedMode = "prod-exec"
    }
}

$Reasons = New-Object System.Collections.Generic.List[string]
if (-not (Test-Path $EnvFile)) {
    Add-Reason -List $Reasons -Text "没有找到 config/local.env，当前只能按演示模式解释。"
}

$PrivateIndexFile = Join-Path $PrivateDir "TABLE_INDEX.private.md"
$PrivateMetricFile = Join-Path $PrivateDir "METRIC_REGISTRY.private.md"
$PrivatePolicyFile = Join-Path $PrivateDir "SENSITIVE_FIELD_POLICY.private.md"
$PolicyFile = Join-Path $RootDir "docs\SENSITIVE_FIELD_POLICY.md"
if (Test-Path $PrivatePolicyFile) {
    $PolicyFile = $PrivatePolicyFile
}

$PrivateTableCardCount = 0
if (Test-Path $PrivateTableCardDir) {
    $PrivateTableCardCount = @(Get-ChildItem -Path $PrivateTableCardDir -Filter "*.private.md" -File).Count
}

$PrivateReady = (
    (Test-Path $PrivateIndexFile) -and
    (Test-Path $PrivateMetricFile) -and
    (Test-Path $PrivatePolicyFile) -and
    ($PrivateTableCardCount -gt 0)
)

$SqlText = Get-Content -Path $SqlFile -Raw -Encoding UTF8
$SqlCheckText = ($SqlText -split "`n" | Where-Object {
    ($_ -notmatch '^\s*--') -and (-not [string]::IsNullOrWhiteSpace($_))
}) -join "`n"
$SqlLower = $SqlCheckText.ToLowerInvariant()

if ($SqlLower -notmatch '^\s*(with\s+|select\s+)') {
    Add-Reason -List $Reasons -Text "SQL 不是以 SELECT 或 WITH ... SELECT 开头。"
}

if ($SqlLower -match '\b(insert|update|delete|drop|alter|create|truncate|merge|grant|revoke)\b') {
    Add-Reason -List $Reasons -Text "SQL 命中了写操作关键字。"
}

if ($RequirePartitionFilter -eq "true" -and -not (Test-SqlHasTimeOrPartitionFilter -SqlLower $SqlLower)) {
    Add-Reason -List $Reasons -Text "SQL 没有识别到分区或时间过滤。"
}

$FoundSensitiveFields = New-Object System.Collections.Generic.List[string]
foreach ($field in Get-MarkdownFields -Path $PolicyFile -HeadingKeyword "禁止") {
    $pattern = '(^|[^a-z0-9_])' + [regex]::Escape($field) + '([^a-z0-9_]|$)'
    if ([regex]::IsMatch($SqlLower, $pattern)) {
        $null = $FoundSensitiveFields.Add($field)
    }
}

if ($FoundSensitiveFields.Count -gt 0) {
    Add-Reason -List $Reasons -Text "SQL 命中敏感字段：$($FoundSensitiveFields -join ', ')"
    if ($AllowSensitiveFields -ne "true") {
        Add-Reason -List $Reasons -Text "ALLOW_SENSITIVE_FIELDS=false，脚本层不会放行敏感字段。"
    }
}

$LimitValue = $null
$limitMatches = [regex]::Matches($SqlLower, 'limit\s+(\d+)')
if ($limitMatches.Count -gt 0) {
    $LimitValue = [int]$limitMatches[$limitMatches.Count - 1].Groups[1].Value
}

$ProcessedSql = $SqlText
$LimitNote = ""
if ((Test-DetailQuery -SqlLower $SqlLower) -and ($null -eq $LimitValue)) {
    $ProcessedSql = [regex]::Replace($SqlText, ';\s*$', '')
    $ProcessedSql = $ProcessedSql + "`nLIMIT $DefaultDetailLimit;`n"
    $LimitValue = $DefaultDetailLimit
    $LimitNote = "明细类 SQL 没有 LIMIT，已自动追加 LIMIT $DefaultDetailLimit。"
}

if ($null -ne $LimitValue -and $LimitValue -gt $MaxExportRows) {
    Add-Reason -List $Reasons -Text "SQL 的 LIMIT=$LimitValue 超过 MAX_EXPORT_ROWS=$MaxExportRows。"
}

$PreflightOk = $false
try {
    & $($MyInvocation.MyCommand.Path.Replace("run_odps.ps1", "preflight.ps1")) *> $null
    if ($LASTEXITCODE -eq 0) {
        $PreflightOk = $true
    }
    else {
        Add-Reason -List $Reasons -Text "preflight 未通过，请先查看 $PreflightReport。"
    }
}
catch {
    Add-Reason -List $Reasons -Text "preflight 运行失败，请先查看 $PreflightReport。"
}

$ExecutionPolicyValue = Get-ExecutionPolicy
if ($ExecutionPolicyValue -in @("Restricted", "AllSigned")) {
    Add-Reason -List $Reasons -Text "当前 PowerShell 执行策略可能拦截脚本，请让维护者按公司规范评估是否改为 RemoteSigned。"
}

$FinalMode = $RequestedMode
if ($RequestedMode -eq "prod-exec") {
    if (-not $PrivateReady) {
        Add-Reason -List $Reasons -Text "private_knowledge 未补齐，不能真实执行。"
        $FinalMode = "blocked"
    }
    if (-not $PreflightOk) {
        $FinalMode = "blocked"
    }
}

if ($RequestedMode -eq "demo-preview" -and $ExecutionEnabled -eq "true") {
    Add-Reason -List $Reasons -Text "DEMO_MODE=true 时仍然只允许演示，不会真实执行。"
}

$ReasonText = ($Reasons -join "`n")
if ($ReasonText -match '写操作关键字|敏感字段|没有识别到分区或时间过滤|不是以 SELECT') {
    $FinalMode = "blocked"
}

if ($RequestedMode -eq "prod-exec" -and $FinalMode -ne "blocked") {
    if (-not [string]::IsNullOrWhiteSpace($OdpsWrapper)) {
        try {
            Get-Command $OdpsWrapper -ErrorAction Stop | Out-Null
        }
        catch {
            Add-Reason -List $Reasons -Text "ODPS 包装命令不存在：$OdpsWrapper"
            $FinalMode = "blocked"
        }
    }

    if (-not (Test-Path $OdpscmdBin)) {
        try {
            Get-Command $OdpscmdBin -ErrorAction Stop | Out-Null
        }
        catch {
            Add-Reason -List $Reasons -Text "ODPSCMD 命令不存在：$OdpscmdBin"
            $FinalMode = "blocked"
        }
    }
}

$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$SqlBaseName = [System.IO.Path]::GetFileNameWithoutExtension($SqlFile)
if ([string]::IsNullOrWhiteSpace($SqlBaseName)) {
    $SqlBaseName = "query"
}
$SqlBaseName = ($SqlBaseName -replace '[^A-Za-z0-9._-]', '_')
$AuditBase = Join-Path $AuditDir "${Timestamp}_${SqlBaseName}_${FinalMode}"
$AuditSqlFile = "${AuditBase}.sql"
$AuditLogFile = "${AuditBase}.log"
$AuditSummaryFile = "${AuditBase}.txt"

$ProcessedSql | Set-Content -Path $AuditSqlFile -Encoding UTF8

function Write-Summary {
    param(
        [string]$Mode,
        [string]$RequestedMode,
        [System.Collections.Generic.List[string]]$ReasonList
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $null = $lines.Add("mode=$Mode")
    $null = $lines.Add("requested_mode=$RequestedMode")
    $null = $lines.Add("sql_file=$SqlFile")
    $null = $lines.Add("audit_sql_file=$AuditSqlFile")
    $null = $lines.Add("audit_log_file=$AuditLogFile")
    $null = $lines.Add("preflight_report=$PreflightReport")
    $null = $lines.Add("demo_mode=$DemoMode")
    $null = $lines.Add("execution_enabled=$ExecutionEnabled")
    $null = $lines.Add("require_partition_filter=$RequirePartitionFilter")
    $null = $lines.Add("allow_sensitive_fields=$AllowSensitiveFields")
    $null = $lines.Add("private_ready=$PrivateReady")
    $null = $lines.Add("preflight_ok=$PreflightOk")
    if (-not [string]::IsNullOrWhiteSpace($LimitNote)) {
        $null = $lines.Add("limit_note=$LimitNote")
    }
    if ($FoundSensitiveFields.Count -gt 0) {
        $null = $lines.Add("sensitive_fields=$($FoundSensitiveFields -join ', ')")
    }
    $null = $lines.Add("reasons:")
    if ($ReasonList.Count -gt 0) {
        foreach ($item in $ReasonList) {
            $null = $lines.Add("- $item")
        }
    }
    else {
        $null = $lines.Add("- 无")
    }
    $lines | Set-Content -Path $AuditSummaryFile -Encoding UTF8
}

function Write-PreviewLog {
    param([string]$Mode, [System.Collections.Generic.List[string]]$ReasonList)

    $lines = New-Object System.Collections.Generic.List[string]
    $null = $lines.Add("模式：$Mode")
    $null = $lines.Add("SQL 文件：$SqlFile")
    $null = $lines.Add("审计 SQL：$AuditSqlFile")
    $null = $lines.Add("审计摘要：$AuditSummaryFile")
    if (-not [string]::IsNullOrWhiteSpace($LimitNote)) {
        $null = $lines.Add($LimitNote)
    }
    switch ($Mode) {
        "demo-preview" { $null = $lines.Add("当前是演示模式，只输出 SQL 草稿和自检结果，不会执行 odpscmd。") }
        "prod-preview" {
            if ($DryRun) {
                $null = $lines.Add("当前是 dry-run 模式，只演练命令，不会真实执行。")
            }
            else {
                $null = $lines.Add("当前是 preview 模式，只做预览，不会真实执行。")
            }
        }
        default { $null = $lines.Add("当前请求已被阻断，详情见下方原因。") }
    }
    if ($ReasonList.Count -gt 0) {
        $null = $lines.Add("")
        $null = $lines.Add("原因：")
        foreach ($item in $ReasonList) {
            $null = $lines.Add("- $item")
        }
    }
    $lines | Tee-Object -FilePath $AuditLogFile
}

if ($FinalMode -ne "prod-exec") {
    Write-PreviewLog -Mode $FinalMode -ReasonList $Reasons
    Write-Summary -Mode $FinalMode -RequestedMode $RequestedMode -ReasonList $Reasons
    if (-not [string]::IsNullOrWhiteSpace($LogFile) -and $LogFile -ne $AuditLogFile) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $LogFile) -Force | Out-Null
        Copy-Item -Path $AuditLogFile -Destination $LogFile -Force
    }
    Write-Host ""
    Write-Host "脚本已结束。当前模式：$FinalMode"
    Write-Host "审计摘要：$AuditSummaryFile"
    exit 0
}

$Command = ""
$ArgumentList = @()
if (-not [string]::IsNullOrWhiteSpace($OdpsWrapper)) {
    $Command = $OdpsWrapper
    $ArgumentList += $OdpscmdBin
}
else {
    $Command = $OdpscmdBin
}

if (-not [string]::IsNullOrWhiteSpace($OdpsConfig)) {
    $ArgumentList += "--config=$OdpsConfig"
}
if (-not [string]::IsNullOrWhiteSpace($OdpsProject)) {
    $ArgumentList += "--project=$OdpsProject"
}
if (-not [string]::IsNullOrWhiteSpace($OdpsEndpoint)) {
    $ArgumentList += "--endpoint=$OdpsEndpoint"
}

if ($OdpsExecMode -eq "script") {
    $ArgumentList += "-s"
    $ArgumentList += $AuditSqlFile
}
else {
    $ArgumentList += "-f"
    $ArgumentList += $AuditSqlFile
}

$headerLines = @(
    "模式：prod-exec",
    "即将执行命令：",
    "$Command $($ArgumentList -join ' ')",
    "审计 SQL：$AuditSqlFile",
    "审计日志：$AuditLogFile",
    "预检报告：$PreflightReport"
)
if (-not [string]::IsNullOrWhiteSpace($LimitNote)) {
    $headerLines += $LimitNote
}
$headerLines | Tee-Object -FilePath $AuditLogFile

& $Command @ArgumentList 2>&1 | Tee-Object -FilePath $AuditLogFile -Append
$ExecExitCode = $LASTEXITCODE

if ($ExecExitCode -ne 0) {
    Add-Reason -List $Reasons -Text "odpscmd 执行失败，退出码=$ExecExitCode"
}

Write-Summary -Mode $FinalMode -RequestedMode $RequestedMode -ReasonList $Reasons

if (-not [string]::IsNullOrWhiteSpace($LogFile) -and $LogFile -ne $AuditLogFile) {
    New-Item -ItemType Directory -Path (Split-Path -Parent $LogFile) -Force | Out-Null
    Copy-Item -Path $AuditLogFile -Destination $LogFile -Force
}

Write-Host ""
Write-Host "执行结束。退出码：$ExecExitCode"
Write-Host "审计摘要：$AuditSummaryFile"

exit $ExecExitCode
