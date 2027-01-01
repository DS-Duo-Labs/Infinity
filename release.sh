#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)}"
XCCONFIG_PATH="${XCCONFIG_PATH:-}"
REMOTE="${REMOTE:-origin}"
RELEASE_BRANCH="${RELEASE_BRANCH:-}"

usage() {
  cat <<USAGE
用法：$(basename "$0") [--release] [-n|--dry-run] [-y|--yes] [-m <说明>] [--xcconfig <路径>] [--branch <分支>]

选项：
  --release            打正式版标签（v<MARKETING_VERSION>）；默认打 Beta 标签
  -n, --dry-run        仅预览版本校验结果与即将生成的标签，不创建也不推送
  -y, --yes            跳过确认提示，直接打标签并推送
  -m, --message <文本> 自定义标签附注信息（默认：Release <标签名>）
  --xcconfig <路径>    显式指定包含 MARKETING_VERSION 的 .xcconfig 文件
  --branch <分支名>    显式指定发版分支（默认自动识别 origin/HEAD，回退为 main）
  --no-fetch           跳过 git fetch --tags（离线调试用）
  -h, --help           显示此帮助信息

版本自动识别顺序：
  1. --xcconfig 显式指定的文件
  2. Config/Shared.xcconfig
  3. 仓库内其他包含 MARKETING_VERSION 的 .xcconfig 文件
  4. 仓库根目录下的 *.xcodeproj/project.pbxproj 中的 MARKETING_VERSION

规则（以代码中的 MARKETING_VERSION 为准）：
  - 代码版本 > 线上最新标签        -> 生成 v<版本>-beta.1（--release 生成 v<版本>）
  - 代码版本 == 线上最新 beta 版本 -> beta 序号 +1（如 v1.0.4-beta.3 -> v1.0.4-beta.4）
  - 代码版本已存在正式版标签        -> 报错退出，提示先升级 MARKETING_VERSION
  - 代码版本 < 线上最新标签        -> 报错退出，提示先升级 MARKETING_VERSION

示例：
  $(basename "$0") --dry-run          # 仅预览下一个标签
  $(basename "$0")                    # 交互确认后打并推送下一个 Beta 标签
  $(basename "$0") -y                 # 直接打并推送下一个 Beta 标签
  $(basename "$0") --release          # 交互确认后打并推送正式版标签
USAGE
}

log() { printf '\n==> %s\n' "$*"; }
warn() { printf '提示：%s\n' "$*" >&2; }
fail() { printf '错误：%s\n' "$*" >&2; exit 1; }

MODE="beta"
DRY_RUN=false
AUTO_YES=false
SKIP_FETCH=false
TAG_MESSAGE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --release)
      MODE="release"
      shift
      ;;
    -n|--dry-run)
      DRY_RUN=true
      shift
      ;;
    -y|--yes)
      AUTO_YES=true
      shift
      ;;
    -m|--message)
      [[ $# -ge 2 ]] || fail "--message 需要提供说明文本"
      TAG_MESSAGE="$2"
      shift 2
      ;;
    --xcconfig)
      [[ $# -ge 2 ]] || fail "--xcconfig 需要提供文件路径"
      XCCONFIG_PATH="$2"
      shift 2
      ;;
    --branch)
      [[ $# -ge 2 ]] || fail "--branch 需要提供分支名"
      RELEASE_BRANCH="$2"
      shift 2
      ;;
    --no-fetch)
      SKIP_FETCH=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      fail "未知参数：$1（使用 -h 查看帮助）"
      ;;
  esac
done

cd "$PROJECT_DIR"

command -v git >/dev/null 2>&1 || fail "未找到 git"
command -v python3 >/dev/null 2>&1 || fail "未找到 python3"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "当前目录不是 Git 仓库：$PROJECT_DIR"

if [[ -z "$RELEASE_BRANCH" ]]; then
  if ORIGIN_HEAD="$(git symbolic-ref --quiet --short "refs/remotes/${REMOTE}/HEAD" 2>/dev/null)"; then
    RELEASE_BRANCH="${ORIGIN_HEAD#${REMOTE}/}"
  elif git show-ref --verify --quiet refs/heads/main; then
    RELEASE_BRANCH="main"
  elif git show-ref --verify --quiet refs/heads/master; then
    RELEASE_BRANCH="master"
  else
    RELEASE_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
  fi
fi

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$CURRENT_BRANCH" != "$RELEASE_BRANCH" ]]; then
  if [[ "$DRY_RUN" == true ]]; then
    warn "当前分支为 $CURRENT_BRANCH（正式发版需在 $RELEASE_BRANCH 分支）"
  else
    fail "当前分支为 $CURRENT_BRANCH，请切换到 $RELEASE_BRANCH 分支后再打标签"
  fi
fi

if ! git diff --quiet || ! git diff --cached --quiet; then
  if [[ "$DRY_RUN" == true ]]; then
    warn "工作区存在未提交的修改（正式执行前需先提交）"
  else
    fail "工作区存在未提交的修改，请先 commit 或 stash 后再执行"
  fi
fi

if [[ "$SKIP_FETCH" == false ]]; then
  log "同步远端标签与分支状态 ($REMOTE)"
  git fetch "$REMOTE" --tags --prune
fi

if git rev-parse --verify "${REMOTE}/${RELEASE_BRANCH}" >/dev/null 2>&1; then
  BEHIND_COUNT="$(git rev-list --count "HEAD..${REMOTE}/${RELEASE_BRANCH}")"
  if [[ "$BEHIND_COUNT" -gt 0 ]]; then
    if [[ "$DRY_RUN" == true ]]; then
      warn "本地落后 ${REMOTE}/${RELEASE_BRANCH} 共 ${BEHIND_COUNT} 个提交"
    else
      fail "本地落后 ${REMOTE}/${RELEASE_BRANCH} 共 ${BEHIND_COUNT} 个提交，请先执行 git pull --rebase"
    fi
  fi
fi

# 自动识别 MARKETING_VERSION 并计算下一个标签
CALC_OUTPUT="$(
  python3 - "$PROJECT_DIR" "$XCCONFIG_PATH" "$MODE" <<'PY'
import glob
import os
import re
import subprocess
import sys

project_dir, explicit_xcconfig, mode = sys.argv[1], sys.argv[2], sys.argv[3]
ver_pattern = re.compile(r"^MARKETING_VERSION\s*=\s*\"?([0-9]+(?:\.[0-9]+){1,2})\"?\s*;?\s*$")

def read_xcconfig_version(path: str):
    if not os.path.isfile(path):
        return None
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        for raw_line in f:
            line = raw_line.split("//", 1)[0].strip()
            m = ver_pattern.match(line)
            if m:
                return m.group(1)
    return None

def read_pbxproj_versions(path: str):
    versions = set()
    if not os.path.isfile(path):
        return versions
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        for raw_line in f:
            line = raw_line.strip()
            m = ver_pattern.match(line)
            if m:
                versions.add(m.group(1))
    return versions

def resolve_marketing_version():
    # 1. 显式指定的 xcconfig
    if explicit_xcconfig:
        p = explicit_xcconfig if os.path.isabs(explicit_xcconfig) else os.path.join(project_dir, explicit_xcconfig)
        if not os.path.isfile(p):
            sys.stderr.write(f"错误：未找到指定的版本配置文件：{p}\n")
            sys.exit(1)
        v = read_xcconfig_version(p)
        if not v:
            sys.stderr.write(f"错误：无法在 {p} 中解析有效的 MARKETING_VERSION（格式应如 1.0.2）\n")
            sys.exit(1)
        return v, os.path.relpath(p, project_dir)

    # 2. 优先检查 Config/Shared.xcconfig
    default_xcconfig = os.path.join(project_dir, "Config", "Shared.xcconfig")
    v = read_xcconfig_version(default_xcconfig)
    if v:
        return v, "Config/Shared.xcconfig"

    # 3. 扫描仓库内其他 .xcconfig（排除构建和依赖目录）
    skip_dirs = {".git", ".build", "DerivedData", "Pods", "Carthage", "build", "node_modules"}
    xcconfig_hits = []
    for root, dirs, files in os.walk(project_dir):
        dirs[:] = sorted(d for d in dirs if d not in skip_dirs and not d.endswith(".xcodeproj") and not d.endswith(".xcworkspace"))
        for name in sorted(files):
            if name.endswith(".xcconfig"):
                p = os.path.join(root, name)
                v = read_xcconfig_version(p)
                if v:
                    xcconfig_hits.append((v, os.path.relpath(p, project_dir)))
    if xcconfig_hits:
        unique_vers = {v for v, _ in xcconfig_hits}
        if len(unique_vers) > 1:
            detail = "，".join(f"{rel}={v}" for v, rel in xcconfig_hits)
            sys.stderr.write(f"错误：发现多个 .xcconfig 含不同 MARKETING_VERSION（{detail}），请使用 --xcconfig 指定。\n")
            sys.exit(1)
        return xcconfig_hits[0]

    # 4. 回退检查根目录 *.xcodeproj/project.pbxproj
    pbxproj_files = sorted(glob.glob(os.path.join(project_dir, "*.xcodeproj", "project.pbxproj")))
    pbx_hits = []
    for p in pbxproj_files:
        vers = read_pbxproj_versions(p)
        if vers:
            pbx_hits.append((vers, os.path.relpath(p, project_dir)))
    if pbx_hits:
        all_vers = set().union(*(vers for vers, _ in pbx_hits))
        if len(all_vers) > 1:
            detail = "，".join(f"{rel}={sorted(vers)}" for vers, rel in pbx_hits)
            sys.stderr.write(
                f"错误：Xcode 工程内各 Target 的 MARKETING_VERSION 不一致（{detail}），请先统一版本号。\n"
            )
            sys.exit(1)
        return next(iter(all_vers)), pbx_hits[0][1]

    sys.stderr.write("错误：未在 .xcconfig 或 *.xcodeproj/project.pbxproj 中找到 MARKETING_VERSION。\n")
    sys.exit(1)

marketing_version, version_source = resolve_marketing_version()

def parse_ver_tuple(ver_str: str):
    parts = [int(p) for p in ver_str.split(".")]
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts)

code_tuple = parse_ver_tuple(marketing_version)

raw_tags = subprocess.check_output(
    ["git", "tag", "--list", "v*"], text=True
).splitlines()

tag_re = re.compile(r"^v([0-9]+(?:\.[0-9]+){1,2})(?:-beta\.([0-9]+))?$")

parsed = []
for t in raw_tags:
    m = tag_re.match(t.strip())
    if not m:
        continue
    v_str = m.group(1)
    beta_str = m.group(2)
    is_release = beta_str is None
    beta_num = 0 if is_release else int(beta_str)
    parsed.append((parse_ver_tuple(v_str), 1 if is_release else 0, beta_num, t.strip()))

parsed.sort()
latest = parsed[-1] if parsed else None
latest_tag = latest[3] if latest else "无"

if latest and latest[0] > code_tuple:
    sys.stderr.write(
        f"错误：代码中的 MARKETING_VERSION（{marketing_version}，来自 {version_source}）"
        f"低于线上最新标签（{latest_tag}），请先提升版本号。\n"
    )
    sys.exit(1)

same_ver_release = [t for vt, is_rel, _, t in parsed if vt == code_tuple and is_rel == 1]
if same_ver_release:
    sys.stderr.write(
        f"错误：线上已存在正式版标签（{same_ver_release[-1]}），"
        f"代码中的 MARKETING_VERSION（{marketing_version}，来自 {version_source}）较低或未递增，"
        f"请先提升版本号。\n"
    )
    sys.exit(1)

if mode == "release":
    next_tag = f"v{marketing_version}"
else:
    same_ver_betas = [bn for vt, is_rel, bn, _ in parsed if vt == code_tuple and is_rel == 0]
    next_beta = (max(same_ver_betas) + 1) if same_ver_betas else 1
    next_tag = f"v{marketing_version}-beta.{next_beta}"

if next_tag in set(t.strip() for t in raw_tags):
    sys.stderr.write(f"错误：标签 {next_tag} 已存在。\n")
    sys.exit(1)

print(f"{marketing_version}\t{version_source}\t{latest_tag}\t{next_tag}")
PY
)"

IFS=$'\t' read -r MARKETING_VERSION VERSION_SOURCE LATEST_TAG NEXT_TAG <<< "$CALC_OUTPUT"
[[ -n "$TAG_MESSAGE" ]] || TAG_MESSAGE="Release $NEXT_TAG"

log "版本检查通过"
printf '  版本来源：%s\n' "$VERSION_SOURCE"
printf '  代码版本 (MARKETING_VERSION)：%s\n' "$MARKETING_VERSION"
printf '  线上最新标签：%s\n' "$LATEST_TAG"
printf '  即将创建标签：%s（%s）\n' "$NEXT_TAG" "$([[ "$MODE" == "release" ]] && echo "正式版" || echo "Beta")"
printf '  目标分支与提交：%s @ %s\n' "$RELEASE_BRANCH" "$(git log -1 --oneline)"

if [[ "$LATEST_TAG" != "无" ]] && git rev-parse --verify "$LATEST_TAG" >/dev/null 2>&1; then
  COMMIT_LIST="$(git log "${LATEST_TAG}..HEAD" --oneline -n 10)"
  if [[ -n "$COMMIT_LIST" ]]; then
    printf '\n自 %s 以来的提交（最多显示 10 条）：\n%s\n' "$LATEST_TAG" "$COMMIT_LIST"
  fi
fi

if [[ "$DRY_RUN" == true ]]; then
  log "Dry-run 模式：未创建标签，也未推送到 $REMOTE"
  exit 0
fi

if [[ "$AUTO_YES" == false ]]; then
  printf '\n确认创建并推送标签 %s 到 %s？[y/N] ' "$NEXT_TAG" "$REMOTE"
  read -r CONFIRM
  case "$CONFIRM" in
    y|Y|yes|YES) ;;
    *)
      printf '已取消。\n'
      exit 0
      ;;
  esac
fi

log "创建附注标签 $NEXT_TAG"
git tag -a "$NEXT_TAG" -m "$TAG_MESSAGE"

log "推送到 ${REMOTE}（${RELEASE_BRANCH} + ${NEXT_TAG}）"
git push "$REMOTE" "$RELEASE_BRANCH" "$NEXT_TAG"

log "完成：已推送 ${NEXT_TAG}，Xcode Cloud 将自动触发构建"
