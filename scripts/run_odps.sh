#!/usr/bin/env bash

# ------------------------------------------------------------
# 作用：
# 1. 读取 config/local.env，并判断当前是 demo 还是 prod。
# 2. 对 SQL 做只读校验、敏感字段校验、分区 / 时间过滤校验。
# 3. 支持 preview / dry-run。
# 4. 无论是否真实执行，都把审计信息写入 outputs/audit。
#
# 说明：
# - 兼容旧写法：bash scripts/run_odps.sh <sql_file> [log_file]
# - 新增写法：bash scripts/run_odps.sh <sql_file> --preview
# - dry-run 与 preview 一样都不会真实执行，只是显式表达“只演练命令”
# ------------------------------------------------------------

set -u
set -o pipefail

usage() {
  cat <<'EOF'
用法：
  bash scripts/run_odps.sh <sql_file> [log_file]
  bash scripts/run_odps.sh <sql_file> [--preview] [--dry-run] [--log-file <path>]

说明：
  --preview   只做预览，不真实执行 odpscmd
  --dry-run   只演练命令，同样不会真实执行
  --log-file  额外复制一份日志到指定路径，便于兼容旧流程
EOF
}

normalize_bool() {
  case "${1:-}" in
    1|true|TRUE|True|yes|YES|Yes|on|ON|On)
      echo "true"
      ;;
    *)
      echo "false"
      ;;
  esac
}

extract_policy_fields() {
  local policy_file="$1"
  local heading_keyword="$2"

  if [[ ! -f "${policy_file}" ]]; then
    return 0
  fi

  awk -v marker="${heading_keyword}" '
    BEGIN { in_section = 0 }
    /^## / {
      in_section = (index($0, marker) > 0)
      next
    }
    in_section && index($0, "`") > 0 {
      line = $0
      sub(/^.*`/, "", line)
      sub(/`.*/, "", line)
      if (length(line) > 0) {
        print tolower(line)
      }
    }
  ' "${policy_file}"
}

sql_has_time_or_partition_filter() {
  local sql_text="$1"

  printf '%s' "${sql_text}" | grep -Eq '\b(ds|dt|date|day|time|snapshot_ds|snapshot_time|order_create_time|pay_time|refund_time|register_date|effective_date)\b[[:space:]]*(=|>|<|>=|<=|between|in)'
}

looks_like_detail_query() {
  local sql_text="$1"

  if printf '%s' "${sql_text}" | grep -Eq '\b(group[[:space:]]+by|count[[:space:]]*\(|sum[[:space:]]*\(|avg[[:space:]]*\(|min[[:space:]]*\(|max[[:space:]]*\()'; then
    return 1
  fi

  return 0
}

POSITIONAL_ARGS=()
PREVIEW="false"
DRY_RUN="false"
CUSTOM_LOG_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --preview)
      PREVIEW="true"
      shift
      ;;
    --dry-run)
      DRY_RUN="true"
      PREVIEW="true"
      shift
      ;;
    --log-file)
      if [[ $# -lt 2 ]]; then
        echo "错误：--log-file 后面必须跟文件路径。"
        usage
        exit 2
      fi
      CUSTOM_LOG_FILE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --*)
      echo "错误：未知参数 $1"
      usage
      exit 2
      ;;
    *)
      POSITIONAL_ARGS+=("$1")
      shift
      ;;
  esac
done

if [[ "${#POSITIONAL_ARGS[@]}" -lt 1 ]]; then
  usage
  exit 1
fi

SQL_FILE="${POSITIONAL_ARGS[0]}"

# 兼容旧版第二个位置参数作为日志路径。
if [[ "${#POSITIONAL_ARGS[@]}" -ge 2 && -z "${CUSTOM_LOG_FILE}" ]]; then
  CUSTOM_LOG_FILE="${POSITIONAL_ARGS[1]}"
fi

if [[ "${#POSITIONAL_ARGS[@]}" -gt 2 ]]; then
  echo "错误：位置参数过多。"
  usage
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${ROOT_DIR}/config/local.env"
OUTPUT_ROOT="${ROOT_DIR}/outputs"
AUDIT_DIR="${OUTPUT_ROOT}/audit"
PREVIEW_REPORT_FILE="${OUTPUT_ROOT}/logs/preflight_mac_linux.txt"
PRIVATE_DIR="${ROOT_DIR}/private_knowledge"
PRIVATE_TABLE_CARD_DIR="${PRIVATE_DIR}/table_cards"

mkdir -p "${OUTPUT_ROOT}/sql" "${OUTPUT_ROOT}/logs" "${OUTPUT_ROOT}/result" "${AUDIT_DIR}" "${OUTPUT_ROOT}/session_table_cards"

if [[ ! -f "${SQL_FILE}" ]]; then
  echo "错误：SQL 文件不存在 -> ${SQL_FILE}"
  exit 1
fi

if [[ -f "${ENV_FILE}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${ENV_FILE}"
  set +a
fi

DEMO_MODE_NORM="$(normalize_bool "${DEMO_MODE:-true}")"
EXECUTION_ENABLED_NORM="$(normalize_bool "${EXECUTION_ENABLED:-false}")"
REQUIRE_PARTITION_FILTER_NORM="$(normalize_bool "${REQUIRE_PARTITION_FILTER:-true}")"
ALLOW_SENSITIVE_FIELDS_NORM="$(normalize_bool "${ALLOW_SENSITIVE_FIELDS:-false}")"

JAVA_BIN="${JAVA_BIN:-java}"
NCS_BIN="${NCS_BIN:-ncs}"
ODPS_WRAPPER="${ODPS_WRAPPER:-}"
ODPSCMD_BIN="${ODPSCMD_BIN:-odpscmd}"
ODPS_EXEC_MODE="${ODPS_EXEC_MODE:-file}"
ODPS_CONFIG="${ODPS_CONFIG:-}"
ODPS_PROJECT="${ODPS_PROJECT:-}"
ODPS_ENDPOINT="${ODPS_ENDPOINT:-}"
DEFAULT_DETAIL_LIMIT="${DEFAULT_DETAIL_LIMIT:-200}"
MAX_EXPORT_ROWS="${MAX_EXPORT_ROWS:-100000}"

REQUESTED_MODE="demo-preview"
if [[ "${DEMO_MODE_NORM}" == "false" ]]; then
  if [[ "${PREVIEW}" == "true" || "${DRY_RUN}" == "true" || "${EXECUTION_ENABLED_NORM}" == "false" ]]; then
    REQUESTED_MODE="prod-preview"
  else
    REQUESTED_MODE="prod-exec"
  fi
fi

REASONS=()
add_reason() {
  REASONS+=("$1")
}

if [[ ! -f "${ENV_FILE}" ]]; then
  add_reason "没有找到 config/local.env，当前只能按演示模式解释。"
fi

PRIVATE_INDEX_FILE="${PRIVATE_DIR}/TABLE_INDEX.private.md"
PRIVATE_METRIC_FILE="${PRIVATE_DIR}/METRIC_REGISTRY.private.md"
PRIVATE_POLICY_FILE="${PRIVATE_DIR}/SENSITIVE_FIELD_POLICY.private.md"
POLICY_FILE="${ROOT_DIR}/docs/SENSITIVE_FIELD_POLICY.md"
if [[ -f "${PRIVATE_POLICY_FILE}" ]]; then
  POLICY_FILE="${PRIVATE_POLICY_FILE}"
fi

PRIVATE_TABLE_CARD_COUNT=0
if [[ -d "${PRIVATE_TABLE_CARD_DIR}" ]]; then
  PRIVATE_TABLE_CARD_COUNT="$(find "${PRIVATE_TABLE_CARD_DIR}" -maxdepth 1 -type f -name '*.private.md' | wc -l | tr -d ' ')"
fi

PRIVATE_READY="false"
if [[ -f "${PRIVATE_INDEX_FILE}" && -f "${PRIVATE_METRIC_FILE}" && -f "${PRIVATE_POLICY_FILE}" && "${PRIVATE_TABLE_CARD_COUNT}" -gt 0 ]]; then
  PRIVATE_READY="true"
fi

SQL_TEXT="$(cat "${SQL_FILE}")"
SQL_CHECK_TEXT="$(printf '%s\n' "${SQL_TEXT}" | sed -E '/^[[:space:]]*--/d;/^[[:space:]]*$/d')"
SQL_LOWER="$(printf '%s' "${SQL_CHECK_TEXT}" | tr '[:upper:]' '[:lower:]')"

if ! printf '%s' "${SQL_LOWER}" | grep -Eq '^[[:space:]]*(with[[:space:]]+|select[[:space:]])'; then
  add_reason "SQL 不是以 SELECT 或 WITH ... SELECT 开头。"
fi

if printf '%s' "${SQL_LOWER}" | grep -Eq '\b(insert|update|delete|drop|alter|create|truncate|merge|grant|revoke)\b'; then
  add_reason "SQL 命中了写操作关键字。"
fi

if [[ "${REQUIRE_PARTITION_FILTER_NORM}" == "true" ]]; then
  if ! sql_has_time_or_partition_filter "${SQL_LOWER}"; then
    add_reason "SQL 没有识别到分区或时间过滤。"
  fi
fi

FOUND_SENSITIVE_FIELDS=()
while IFS= read -r blocked_field; do
  [[ -z "${blocked_field}" ]] && continue
  if printf '%s' "${SQL_LOWER}" | grep -Eq "(^|[^a-z0-9_])${blocked_field}([^a-z0-9_]|$)"; then
    FOUND_SENSITIVE_FIELDS+=("${blocked_field}")
  fi
done < <(extract_policy_fields "${POLICY_FILE}" "禁止")

if [[ "${#FOUND_SENSITIVE_FIELDS[@]}" -gt 0 ]]; then
  add_reason "SQL 命中敏感字段：${FOUND_SENSITIVE_FIELDS[*]}"
  if [[ "${ALLOW_SENSITIVE_FIELDS_NORM}" != "true" ]]; then
    add_reason "ALLOW_SENSITIVE_FIELDS=false，脚本层不会放行敏感字段。"
  fi
fi

LIMIT_VALUE="$(printf '%s' "${SQL_LOWER}" | grep -Eo 'limit[[:space:]]+[0-9]+' | awk '{print $2}' | tail -n 1)"
PROCESSED_SQL="${SQL_TEXT}"
LIMIT_NOTE=""

if looks_like_detail_query "${SQL_LOWER}" && [[ -z "${LIMIT_VALUE}" ]]; then
  PROCESSED_SQL="$(printf '%s\n' "${SQL_TEXT}" | sed -E '$s/[[:space:]]*;?[[:space:]]*$//')"
  PROCESSED_SQL="${PROCESSED_SQL}"$'\n'"LIMIT ${DEFAULT_DETAIL_LIMIT};"$'\n'
  LIMIT_VALUE="${DEFAULT_DETAIL_LIMIT}"
  LIMIT_NOTE="明细类 SQL 没有 LIMIT，已自动追加 LIMIT ${DEFAULT_DETAIL_LIMIT}。"
fi

if [[ -n "${LIMIT_VALUE}" ]] && (( LIMIT_VALUE > MAX_EXPORT_ROWS )); then
  add_reason "SQL 的 LIMIT=${LIMIT_VALUE} 超过 MAX_EXPORT_ROWS=${MAX_EXPORT_ROWS}。"
fi

PREFLIGHT_OK="false"
if bash "${SCRIPT_DIR}/preflight.sh" >/dev/null 2>&1; then
  PREFLIGHT_OK="true"
else
  add_reason "preflight 未通过，请先查看 ${PREVIEW_REPORT_FILE}。"
fi

FINAL_MODE="${REQUESTED_MODE}"

if [[ "${REQUESTED_MODE}" == "prod-exec" ]]; then
  if [[ "${PRIVATE_READY}" != "true" ]]; then
    add_reason "private_knowledge 未补齐，不能真实执行。"
    FINAL_MODE="blocked"
  fi
  if [[ "${PREFLIGHT_OK}" != "true" ]]; then
    FINAL_MODE="blocked"
  fi
fi

if [[ "${REQUESTED_MODE}" == "demo-preview" && "${EXECUTION_ENABLED_NORM}" == "true" ]]; then
  add_reason "DEMO_MODE=true 时仍然只允许演示，不会真实执行。"
fi

if [[ "${#REASONS[@]}" -gt 0 ]]; then
  # demo-preview 和 prod-preview 可以容纳“提醒”，但安全边界相关问题要阻断。
  # 这里用简单规则：只要命中只读限制、敏感字段或缺少时间过滤，就统一 blocked。
  if printf '%s\n' "${REASONS[@]}" | grep -Eq '写操作关键字|敏感字段|没有识别到分区或时间过滤|不是以 SELECT'; then
    FINAL_MODE="blocked"
  fi
fi

if [[ "${REQUESTED_MODE}" == "prod-exec" && "${FINAL_MODE}" != "blocked" ]]; then
  if [[ -n "${ODPS_WRAPPER}" ]] && ! command -v "${ODPS_WRAPPER}" >/dev/null 2>&1; then
    add_reason "ODPS 包装命令不存在：${ODPS_WRAPPER}"
    FINAL_MODE="blocked"
  fi

  if [[ ! -x "${ODPSCMD_BIN}" && ! -f "${ODPSCMD_BIN}" ]] && ! command -v "${ODPSCMD_BIN}" >/dev/null 2>&1; then
    add_reason "ODPSCMD 命令不存在：${ODPSCMD_BIN}"
    FINAL_MODE="blocked"
  fi
fi

TIMESTAMP="$(date '+%Y%m%d_%H%M%S')"
SQL_BASE_NAME="$(basename "${SQL_FILE%.*}")"
SQL_BASE_NAME="$(printf '%s' "${SQL_BASE_NAME}" | tr -cs 'A-Za-z0-9._-' '_')"
if [[ -z "${SQL_BASE_NAME}" ]]; then
  SQL_BASE_NAME="query"
fi

AUDIT_BASE="${AUDIT_DIR}/${TIMESTAMP}_${SQL_BASE_NAME}_${FINAL_MODE}"
AUDIT_SQL_FILE="${AUDIT_BASE}.sql"
AUDIT_LOG_FILE="${AUDIT_BASE}.log"
AUDIT_SUMMARY_FILE="${AUDIT_BASE}.txt"

printf '%s\n' "${PROCESSED_SQL}" > "${AUDIT_SQL_FILE}"

write_summary() {
  {
    echo "mode=${FINAL_MODE}"
    echo "requested_mode=${REQUESTED_MODE}"
    echo "sql_file=${SQL_FILE}"
    echo "audit_sql_file=${AUDIT_SQL_FILE}"
    echo "audit_log_file=${AUDIT_LOG_FILE}"
    echo "preflight_report=${PREVIEW_REPORT_FILE}"
    echo "demo_mode=${DEMO_MODE_NORM}"
    echo "execution_enabled=${EXECUTION_ENABLED_NORM}"
    echo "require_partition_filter=${REQUIRE_PARTITION_FILTER_NORM}"
    echo "allow_sensitive_fields=${ALLOW_SENSITIVE_FIELDS_NORM}"
    echo "private_ready=${PRIVATE_READY}"
    echo "preflight_ok=${PREFLIGHT_OK}"
    if [[ -n "${LIMIT_NOTE}" ]]; then
      echo "limit_note=${LIMIT_NOTE}"
    fi
    if [[ "${#FOUND_SENSITIVE_FIELDS[@]}" -gt 0 ]]; then
      echo "sensitive_fields=${FOUND_SENSITIVE_FIELDS[*]}"
    fi
    echo "reasons:"
    if [[ "${#REASONS[@]}" -gt 0 ]]; then
      for item in "${REASONS[@]}"; do
        echo "- ${item}"
      done
    else
      echo "- 无"
    fi
  } > "${AUDIT_SUMMARY_FILE}"
}

write_preview_log() {
  {
    echo "模式：${FINAL_MODE}"
    echo "SQL 文件：${SQL_FILE}"
    echo "审计 SQL：${AUDIT_SQL_FILE}"
    echo "审计摘要：${AUDIT_SUMMARY_FILE}"
    if [[ -n "${LIMIT_NOTE}" ]]; then
      echo "${LIMIT_NOTE}"
    fi
    if [[ "${FINAL_MODE}" == "demo-preview" ]]; then
      echo "当前是演示模式，只输出 SQL 草稿和自检结果，不会执行 odpscmd。"
    elif [[ "${FINAL_MODE}" == "prod-preview" ]]; then
      if [[ "${DRY_RUN}" == "true" ]]; then
        echo "当前是 dry-run 模式，只演练命令，不会真实执行。"
      else
        echo "当前是 preview 模式，只做预览，不会真实执行。"
      fi
    else
      echo "当前请求已被阻断，详情见下方原因。"
    fi
    if [[ "${#REASONS[@]}" -gt 0 ]]; then
      echo
      echo "原因："
      for item in "${REASONS[@]}"; do
        echo "- ${item}"
      done
    fi
  } | tee "${AUDIT_LOG_FILE}"
}

if [[ "${FINAL_MODE}" != "prod-exec" ]]; then
  write_preview_log
  write_summary
  if [[ -n "${CUSTOM_LOG_FILE}" && "${CUSTOM_LOG_FILE}" != "${AUDIT_LOG_FILE}" ]]; then
    mkdir -p "$(dirname "${CUSTOM_LOG_FILE}")"
    cp "${AUDIT_LOG_FILE}" "${CUSTOM_LOG_FILE}"
  fi
  echo
  echo "脚本已结束。当前模式：${FINAL_MODE}"
  echo "审计摘要：${AUDIT_SUMMARY_FILE}"
  exit 0
fi

CMD=()
if [[ -n "${ODPS_WRAPPER}" ]]; then
  CMD+=("${ODPS_WRAPPER}")
fi
CMD+=("${ODPSCMD_BIN}")

if [[ -n "${ODPS_CONFIG}" ]]; then
  CMD+=("--config=${ODPS_CONFIG}")
fi
if [[ -n "${ODPS_PROJECT}" ]]; then
  CMD+=("--project=${ODPS_PROJECT}")
fi
if [[ -n "${ODPS_ENDPOINT}" ]]; then
  CMD+=("--endpoint=${ODPS_ENDPOINT}")
fi

case "${ODPS_EXEC_MODE}" in
  script)
    CMD+=("-s" "${AUDIT_SQL_FILE}")
    ;;
  file|*)
    CMD+=("-f" "${AUDIT_SQL_FILE}")
    ;;
esac

{
  echo "模式：prod-exec"
  echo "即将执行命令："
  printf ' %q' "${CMD[@]}"
  echo
  echo "审计 SQL：${AUDIT_SQL_FILE}"
  echo "审计日志：${AUDIT_LOG_FILE}"
  echo "预检报告：${PREVIEW_REPORT_FILE}"
  if [[ -n "${LIMIT_NOTE}" ]]; then
    echo "${LIMIT_NOTE}"
  fi
  echo
  "${CMD[@]}" 2>&1
} | tee "${AUDIT_LOG_FILE}"

EXEC_EXIT_CODE="${PIPESTATUS[0]}"

if [[ "${EXEC_EXIT_CODE}" -ne 0 ]]; then
  add_reason "odpscmd 执行失败，退出码=${EXEC_EXIT_CODE}"
fi

write_summary

if [[ -n "${CUSTOM_LOG_FILE}" && "${CUSTOM_LOG_FILE}" != "${AUDIT_LOG_FILE}" ]]; then
  mkdir -p "$(dirname "${CUSTOM_LOG_FILE}")"
  cp "${AUDIT_LOG_FILE}" "${CUSTOM_LOG_FILE}"
fi

echo
echo "执行结束。退出码：${EXEC_EXIT_CODE}"
echo "审计摘要：${AUDIT_SUMMARY_FILE}"

exit "${EXEC_EXIT_CODE}"
