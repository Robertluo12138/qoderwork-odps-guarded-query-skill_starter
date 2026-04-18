#!/usr/bin/env bash

# ------------------------------------------------------------
# 作用：
# 1. 检查当前 Mac / Linux 环境是否适合这个 Skill 的 demo / prod 流程。
# 2. 检查 local.env、输出目录、私有知识文件和命令可用性。
# 3. 给不会写代码的同学生成一份可读的体检报告。
#
# 说明：
# - 这个脚本不会执行 SQL。
# - 它只负责告诉你：当前是 demo 还是 prod，能不能进一步进入执行流程。
# ------------------------------------------------------------

set -u
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${ROOT_DIR}/config/local.env"
OUTPUT_ROOT="${ROOT_DIR}/outputs"
LOG_DIR="${OUTPUT_ROOT}/logs"
AUDIT_DIR="${OUTPUT_ROOT}/audit"
REPORT_FILE="${LOG_DIR}/preflight_mac_linux.txt"
PRIVATE_DIR="${ROOT_DIR}/private_knowledge"
PRIVATE_TABLE_CARD_DIR="${PRIVATE_DIR}/table_cards"

mkdir -p "${OUTPUT_ROOT}/sql" "${LOG_DIR}" "${OUTPUT_ROOT}/result" "${AUDIT_DIR}" "${OUTPUT_ROOT}/session_table_cards"

# 读取 local.env。这里直接 source，是因为模板文件就是简单的 KEY=VALUE。
# 如果文件不存在，脚本会继续跑，并使用安全默认值。
if [[ -f "${ENV_FILE}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${ENV_FILE}"
  set +a
fi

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

CURRENT_MODE="demo-preview"
if [[ "${DEMO_MODE_NORM}" == "false" && "${EXECUTION_ENABLED_NORM}" == "false" ]]; then
  CURRENT_MODE="prod-preview"
elif [[ "${DEMO_MODE_NORM}" == "false" && "${EXECUTION_ENABLED_NORM}" == "true" ]]; then
  CURRENT_MODE="prod-exec"
fi

WARNINGS=()
BLOCKERS=()

add_warning() {
  WARNINGS+=("$1")
}

add_blocker() {
  BLOCKERS+=("$1")
}

check_cmd() {
  local label="$1"
  local cmd_name="$2"
  local required="$3"

  if command -v "${cmd_name}" >/dev/null 2>&1; then
    echo "[OK] ${label}: ${cmd_name} -> $(command -v "${cmd_name}")"
    return 0
  fi

  if [[ "${required}" == "true" ]]; then
    add_blocker "${label} 缺失：${cmd_name}"
    echo "[BLOCK] ${label}: 没有找到命令 ${cmd_name}"
  else
    add_warning "${label} 缺失：${cmd_name}"
    echo "[WARN] ${label}: 没有找到命令 ${cmd_name}"
  fi
  return 1
}

private_required_for_exec="false"
if [[ "${CURRENT_MODE}" == "prod-exec" ]]; then
  private_required_for_exec="true"
fi

PRIVATE_INDEX_FILE="${PRIVATE_DIR}/TABLE_INDEX.private.md"
PRIVATE_METRIC_FILE="${PRIVATE_DIR}/METRIC_REGISTRY.private.md"
PRIVATE_POLICY_FILE="${PRIVATE_DIR}/SENSITIVE_FIELD_POLICY.private.md"

PRIVATE_TABLE_CARD_COUNT=0
if [[ -d "${PRIVATE_TABLE_CARD_DIR}" ]]; then
  PRIVATE_TABLE_CARD_COUNT="$(find "${PRIVATE_TABLE_CARD_DIR}" -maxdepth 1 -type f -name '*.private.md' | wc -l | tr -d ' ')"
fi

WRITABLE_AUDIT_CHECK="false"
WRITE_TEST_FILE="${AUDIT_DIR}/.preflight_write_test"
if : > "${WRITE_TEST_FILE}" 2>/dev/null; then
  WRITABLE_AUDIT_CHECK="true"
  rm -f "${WRITE_TEST_FILE}"
else
  add_blocker "outputs/audit 不可写"
fi

{
  echo "=================================================="
  echo "Preflight Report (Mac/Linux)"
  echo "=================================================="
  echo "仓库根目录: ${ROOT_DIR}"
  echo "配置文件: ${ENV_FILE}"
  echo "生成时间: $(date '+%Y-%m-%d %H:%M:%S')"
  echo

  echo "[当前模式]"
  echo "CURRENT_MODE=${CURRENT_MODE}"
  echo "DEMO_MODE=${DEMO_MODE_NORM}"
  echo "EXECUTION_ENABLED=${EXECUTION_ENABLED_NORM}"
  echo "REQUIRE_PARTITION_FILTER=${REQUIRE_PARTITION_FILTER_NORM}"
  echo "ALLOW_SENSITIVE_FIELDS=${ALLOW_SENSITIVE_FIELDS_NORM}"
  echo "DEFAULT_DETAIL_LIMIT=${DEFAULT_DETAIL_LIMIT}"
  echo "MAX_EXPORT_ROWS=${MAX_EXPORT_ROWS}"
  echo

  echo "[基础环境]"
  echo "当前用户: $(whoami)"
  echo "当前 shell: ${SHELL:-unknown}"
  echo "系统信息: $(uname -a)"
  echo

  echo "[配置文件检查]"
  if [[ -f "${ENV_FILE}" ]]; then
    echo "[OK] 已找到 config/local.env"
  else
    add_warning "没有找到 config/local.env，当前只能按演示模式使用"
    echo "[WARN] 没有找到 config/local.env，脚本将按安全默认值理解为 demo 模式"
  fi
  echo "JAVA_BIN=${JAVA_BIN}"
  echo "NCS_BIN=${NCS_BIN}"
  echo "ODPS_WRAPPER=${ODPS_WRAPPER}"
  echo "ODPSCMD_BIN=${ODPSCMD_BIN}"
  echo "ODPS_EXEC_MODE=${ODPS_EXEC_MODE}"
  echo "ODPS_CONFIG=${ODPS_CONFIG}"
  echo "ODPS_PROJECT=${ODPS_PROJECT}"
  echo "ODPS_ENDPOINT=${ODPS_ENDPOINT}"
  echo

  echo "[目录检查]"
  for dir_item in \
    "${ROOT_DIR}/docs" \
    "${ROOT_DIR}/scripts" \
    "${ROOT_DIR}/templates" \
    "${OUTPUT_ROOT}" \
    "${OUTPUT_ROOT}/sql" \
    "${LOG_DIR}" \
    "${OUTPUT_ROOT}/result" \
    "${AUDIT_DIR}" \
    "${OUTPUT_ROOT}/session_table_cards"; do
    if [[ -d "${dir_item}" ]]; then
      echo "[OK] 目录存在: ${dir_item}"
    else
      echo "[WARN] 目录不存在: ${dir_item}"
      add_warning "目录不存在：${dir_item}"
    fi
  done
  if [[ "${WRITABLE_AUDIT_CHECK}" == "true" ]]; then
    echo "[OK] outputs/audit 可写"
  else
    echo "[BLOCK] outputs/audit 不可写"
  fi
  echo

  echo "[公开规则文件检查]"
  for file_item in \
    "${ROOT_DIR}/SKILL.md" \
    "${ROOT_DIR}/docs/SAFE_GUARDRAILS.md" \
    "${ROOT_DIR}/docs/SENSITIVE_FIELD_POLICY.md" \
    "${ROOT_DIR}/docs/REQUEST_CHECKLIST.md" \
    "${ROOT_DIR}/docs/TABLE_INDEX.md" \
    "${ROOT_DIR}/docs/METRIC_REGISTRY.md"; do
    if [[ -f "${file_item}" ]]; then
      echo "[OK] 文件存在: ${file_item}"
    else
      echo "[BLOCK] 文件缺失: ${file_item}"
      add_blocker "缺少公开规则文件：${file_item}"
    fi
  done
  echo

  echo "[私有知识检查]"
  if [[ -f "${PRIVATE_INDEX_FILE}" ]]; then
    echo "[OK] 已找到真实表索引: ${PRIVATE_INDEX_FILE}"
  else
    echo "[WARN] 未找到真实表索引: ${PRIVATE_INDEX_FILE}"
    if [[ "${private_required_for_exec}" == "true" ]]; then
      add_blocker "缺少真实表索引"
    else
      add_warning "未找到真实表索引，当前只能做 demo 或 preview"
    fi
  fi

  if [[ -f "${PRIVATE_METRIC_FILE}" ]]; then
    echo "[OK] 已找到真实指标注册表: ${PRIVATE_METRIC_FILE}"
  else
    echo "[WARN] 未找到真实指标注册表: ${PRIVATE_METRIC_FILE}"
    if [[ "${private_required_for_exec}" == "true" ]]; then
      add_blocker "缺少真实指标注册表"
    else
      add_warning "未找到真实指标注册表，当前只能做 demo 或 preview"
    fi
  fi

  if [[ -f "${PRIVATE_POLICY_FILE}" ]]; then
    echo "[OK] 已找到真实敏感字段策略: ${PRIVATE_POLICY_FILE}"
  else
    echo "[WARN] 未找到真实敏感字段策略: ${PRIVATE_POLICY_FILE}"
    if [[ "${private_required_for_exec}" == "true" ]]; then
      add_blocker "缺少真实敏感字段策略"
    else
      add_warning "未找到真实敏感字段策略，当前只能做 demo 或 preview"
    fi
  fi

  echo "[INFO] 真实表卡数量: ${PRIVATE_TABLE_CARD_COUNT}"
  if [[ "${PRIVATE_TABLE_CARD_COUNT}" -gt 0 ]]; then
    echo "[OK] private_knowledge/table_cards 中已存在真实表卡"
  else
    echo "[WARN] private_knowledge/table_cards 中还没有真实表卡"
    if [[ "${private_required_for_exec}" == "true" ]]; then
      add_blocker "至少需要一张真实表卡"
    else
      add_warning "还没有真实表卡，当前只能做 demo 或 preview"
    fi
  fi
  echo

  echo "[命令检查]"
  command_required_for_exec="false"
  if [[ "${CURRENT_MODE}" == "prod-exec" ]]; then
    command_required_for_exec="true"
  fi
  check_cmd "Java" "${JAVA_BIN}" "${command_required_for_exec}"
  check_cmd "NCS" "${NCS_BIN}" "false"
  if [[ -n "${ODPS_WRAPPER}" ]]; then
    check_cmd "ODPS 包装命令" "${ODPS_WRAPPER}" "${command_required_for_exec}"
  fi
  if [[ -x "${ODPSCMD_BIN}" || -f "${ODPSCMD_BIN}" ]]; then
    echo "[OK] ODPSCMD 路径存在: ${ODPSCMD_BIN}"
  else
    check_cmd "ODPSCMD" "${ODPSCMD_BIN}" "${command_required_for_exec}"
  fi
  echo

  echo "[结论]"
  if [[ "${CURRENT_MODE}" == "demo-preview" ]]; then
    echo "当前是演示模式：默认只允许提需求、读规则、生成 SQL 草稿和自检。"
  elif [[ "${CURRENT_MODE}" == "prod-preview" ]]; then
    echo "当前是生产预览模式：可以做 preview / dry-run，但不会真实执行。"
  else
    echo "当前请求的是生产执行模式：只有所有阻断项都清空时才允许真实执行。"
  fi

  if [[ "${#BLOCKERS[@]}" -gt 0 ]]; then
    echo
    echo "[阻断项]"
    for item in "${BLOCKERS[@]}"; do
      echo "- ${item}"
    done
  fi

  if [[ "${#WARNINGS[@]}" -gt 0 ]]; then
    echo
    echo "[提醒项]"
    for item in "${WARNINGS[@]}"; do
      echo "- ${item}"
    done
  fi

  echo "=================================================="
} | tee "${REPORT_FILE}"

echo
echo "检查报告已保存到: ${REPORT_FILE}"

if [[ "${#BLOCKERS[@]}" -gt 0 ]]; then
  exit 1
fi

exit 0
