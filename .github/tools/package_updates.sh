#!/bin/bash
set -euo pipefail

readonly -a PACKAGES=(
    anidesk
    antigravity
    balena-etcher
    chatgpt
    claude
    gnome-software-plugin-stplr
    happ
    netbird
    openbot
    opencode
    parsec
    pineconemc
    tailscale
    telegram
    yandex-music
)
readonly chatgpt_deb_base_url='https://persistent.oaistatic.com/codex-app-prod/linux/deb/latest'

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/../.." && pwd)"

die() {
    echo "package_updates: $*" >&2
    exit 1
}

require_package() {
    local requested="$1"
    local package
    for package in "${PACKAGES[@]}"; do
        [[ "$package" == "$requested" ]] && return 0
    done
    die "unknown package: ${requested}"
}

current_version() {
    stplr-spec get-field --path "${repo_root}/$1/Staplerfile" version
}

github_json() {
    local url="$1"
    local -a headers=(
        -H 'Accept: application/vnd.github+json'
        -H 'X-GitHub-Api-Version: 2022-11-28'
    )
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        headers+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
    fi
    curl --retry 3 --retry-delay 2 --retry-all-errors \
        --connect-timeout 30 --max-time 120 -fsSL "${headers[@]}" "$url"
}

git_latest_stable_tag() {
    local repository="$1"
    local attempt tag=''

    for attempt in 1 2 3; do
        tag="$(
            GIT_TERMINAL_PROMPT=0 timeout 60s \
                git ls-remote --tags --refs "https://github.com/${repository}.git" |
                awk '{sub("refs/tags/", "", $2); sub(/^v/, "", $2); print $2}' |
                grep -E '^[0-9]+\.[0-9]' |
                grep -Eiv '(^|[-_.])(alpha|beta|rc|pre|preview)([-_.0-9]|$)' |
                sort -V |
                tail -1
        )" || tag=''
        if [[ -n "$tag" ]]; then
            printf '%s\n' "$tag"
            return 0
        fi
        sleep "$((attempt * 2))"
    done

    return 1
}

github_latest_release() {
    local repository="$1"
    local tag='' releases release_count
    if releases="$(github_json "https://api.github.com/repos/${repository}/releases?per_page=30")" &&
        release_count="$(jq -er '
            if type == "array" and all(.[];
                type == "object" and
                (.draft | type) == "boolean" and
                (.prerelease | type) == "boolean" and
                (.tag_name | type) == "string")
            then length else error("invalid release response") end
        ' <<<"$releases" 2>/dev/null)"; then
        tag="$(
            jq -r '
                .[]
                | select(.draft == false and .prerelease == false)
                | .tag_name
                | sub("^v"; "")
                | select(test("^[0-9]+\\.[0-9]"))
                | select(test("(?:^|[-_.])(alpha|beta|rc|pre|preview)(?:[-_.0-9]|$)"; "i") | not)
            ' <<<"$releases" |
            sort -V |
            tail -1
        )" || return
        # A valid release response is authoritative about draft/prerelease
        # flags, including numeric tags without an -rc suffix. Do not undo
        # that decision through ls-remote. An empty release list still permits
        # projects which publish tags only; an unavailable/malformed API does
        # not disable the existing bounded tag fallback either.
        if [[ -z "$tag" && "$release_count" -gt 0 ]]; then
            echo "package_updates: no eligible stable release among the first 30 releases for ${repository}" >&2
            return 1
        fi
    fi

    if [[ -z "$tag" ]]; then
        tag="$(git_latest_stable_tag "$repository")" || tag=''
    fi

    [[ -n "$tag" ]] || {
        echo "package_updates: cannot determine latest release for ${repository}" >&2
        return 1
    }
    printf '%s\n' "${tag#v}"
}

version_is_newer() {
    local candidate="$1"
    local baseline="$2"
    local highest candidate_base baseline_base
    local prerelease_pattern='[-_.](alpha|beta|rc|pre|preview)([-_.]?[0-9].*)?$'
    [[ "$candidate" != "$baseline" ]] || return 1

    candidate_base="$(sed -E "s/${prerelease_pattern}//I" <<<"$candidate")"
    baseline_base="$(sed -E "s/${prerelease_pattern}//I" <<<"$baseline")"
    if [[ "$candidate_base" == "$baseline_base" ]]; then
        if [[ "$candidate" =~ $prerelease_pattern ]] &&
            [[ ! "$baseline" =~ $prerelease_pattern ]]; then
            return 1
        fi
        if [[ ! "$candidate" =~ $prerelease_pattern ]] &&
            [[ "$baseline" =~ $prerelease_pattern ]]; then
            return 0
        fi
    fi

    highest="$(printf '%s\n%s\n' "$candidate" "$baseline" | sort -V | tail -1)"
    [[ "$highest" == "$candidate" ]]
}

is_mutable_source_package() {
    case "$1" in
    # Antigravity has immutable archives, but the selected build can change
    # without a version bump. Track its full hub ID through the same snapshot
    # lane as mutable downloads, without duplicating that ID in the recipe.
    antigravity | chatgpt | gnome-software-plugin-stplr | parsec) return 0 ;;
    *) return 1 ;;
    esac
}

http_etag_fingerprint() {
    local url="$1"
    local headers etag
    headers="$(
        curl --retry 3 --retry-delay 2 --retry-all-errors \
            --connect-timeout 30 --max-time 120 -fsSIL "$url"
    )" || return
    etag="$(
        awk '
            toupper($1) ~ /^HTTP\// {
                status = $2
                gsub(/\r/, "", status)
                value = ""
            }
            tolower($1) == "etag:" {
                value = $2
                gsub(/\r/, "", value)
                gsub(/"/, "", value)
            }
            END {
                if (status !~ /^2[0-9][0-9]$/ || value == "") exit 1
                print value
            }
        ' <<<"$headers"
    )" || {
        echo "package_updates: upstream did not return a successful final response with ETag for ${url}" >&2
        return 1
    }
    printf '%s' "$etag" | sha256sum | awk '{print $1}'
}

source_fingerprints() {
    local package="$1"
    local fingerprint
    require_package "$package"
    case "$package" in
    antigravity)
        fingerprint="$(latest_antigravity_hub)" || return
        fingerprint="$(printf '%s' "$fingerprint" | sha256sum | awk '{print $1}')"
        printf 'source_fingerprint\t%s\n' "$fingerprint"
        ;;
    chatgpt)
        fingerprint="$(http_etag_fingerprint \
            "${chatgpt_deb_base_url}/chatgpt_amd64.deb")" || return
        printf 'source_fingerprint_amd64\t%s\n' "$fingerprint"
        fingerprint="$(http_etag_fingerprint \
            "${chatgpt_deb_base_url}/chatgpt_arm64.deb")" || return
        printf 'source_fingerprint_arm64\t%s\n' "$fingerprint"
        ;;
    gnome-software-plugin-stplr)
        "${repo_root}/${package}/.stapler/update-run" --fingerprints
        ;;
    parsec)
        fingerprint="$(http_etag_fingerprint \
            'https://builds.parsec.app/package/parsec-linux.deb')" || return
        printf 'source_fingerprint\t%s\n' "$fingerprint"
        ;;
    *) die "package has no mutable source fingerprint: ${package}" ;;
    esac
}

recipe_source_fingerprint() {
    local package="$1"
    local field="$2"
    local hub
    if [[ "$package" == antigravity ]]; then
        [[ "$field" == source_fingerprint ]] || return 2
        hub="$(stplr-spec get-field --path "${repo_root}/${package}/Staplerfile" upstream_hub)" || return 2
        [[ "$hub" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] || return 2
        printf '%s' "$hub" | sha256sum | awk '{print $1}'
    else
        stplr-spec get-field --path "${repo_root}/${package}/Staplerfile" "$field"
    fi
}

source_fingerprints_json() {
    local package="$1"
    local output
    output="$(source_fingerprints "$package")" || return
    jq -cRn '
        [inputs | select(length > 0) | split("\t") |
            {key: .[0], value: .[1]}]
        | from_entries
    ' <<<"$output"
}

fingerprints_match_recipe() {
    local package="$1"
    local fingerprints_json="$2"
    local field fingerprint stored count=0
    while IFS=$'\t' read -r field fingerprint; do
        [[ "$field" =~ ^source_fingerprint(_(amd64|arm64))?$ ]] || return 2
        [[ "$fingerprint" =~ ^[0-9a-f]{64}$ ]] || return 2
        stored="$(recipe_source_fingerprint "$package" "$field")" || return 2
        [[ "$stored" =~ ^[0-9a-f]{64}$ ]] || return 2
        [[ "$stored" == "$fingerprint" ]] || return 1
        count=$((count + 1))
    done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' <<<"$fingerprints_json")
    [[ "$count" -gt 0 ]] || return 2
}

source_fingerprint_drifted() {
    local package="$1"
    local field fingerprint stored fingerprints_output
    local drifted=1
    fingerprints_output="$(source_fingerprints "$package")" || return 2
    while IFS=$'\t' read -r field fingerprint; do
        [[ "$fingerprint" =~ ^[0-9a-f]{64}$ ]] || return 2
        stored="$(recipe_source_fingerprint "$package" "$field")" || return 2
        [[ "$stored" =~ ^[0-9a-f]{64}$ ]] || return 2
        if [[ "$stored" != "$fingerprint" ]]; then
            drifted=0
        fi
    done <<<"$fingerprints_output"
    return "$drifted"
}

latest_anidesk() {
    local version
    version="$(
        GIT_TERMINAL_PROMPT=0 timeout 60s \
            git ls-remote --tags --refs https://github.com/theDesConnet/AniDesk.git 'refs/tags/v*' |
            awk '{sub("refs/tags/v", "", $2); print $2}' |
            sort -V |
            tail -1
    )"
    [[ -n "$version" ]] || die 'cannot determine latest AniDesk version'
    printf '%s\n' "$version"
}

latest_antigravity_hub() {
    local hub
    hub="$(
        curl --retry 3 --retry-delay 2 --retry-all-errors \
            --connect-timeout 30 --max-time 120 -fsSL \
            'https://antigravity.google/download/' |
            python3 -c '
import re
import sys
from html.parser import HTMLParser
from urllib.parse import urlsplit

class Downloads(HTMLParser):
    def __init__(self):
        super().__init__()
        self.builds = {"x64": set(), "arm": set()}

    def handle_starttag(self, tag, attrs):
        if tag != "a":
            return
        for key, value in attrs:
            if key != "href" or not value:
                continue
            url = urlsplit(value)
            if (url.scheme, url.netloc, url.query, url.fragment) != (
                "https", "storage.googleapis.com", "", ""
            ):
                continue
            match = re.fullmatch(
                r"/antigravity-public/antigravity-hub/"
                r"([0-9]+\.[0-9]+\.[0-9]+-[0-9]+)/linux-(x64|arm)/Antigravity\.tar\.gz",
                url.path,
            )
            if match:
                self.builds[match[2]].add(match[1])

page = Downloads()
page.feed(sys.stdin.read())
page.close()
if len(page.builds["x64"]) != 1 or page.builds["x64"] != page.builds["arm"]:
    raise SystemExit("Antigravity download page must identify one matching App build for x64 and arm64")
print(next(iter(page.builds["x64"])))
'
    )" || return
    [[ -z "${1:-}" || "${hub%-*}" == "$1" ]] || {
        echo "package_updates: Antigravity App ${1} is not the published build (${hub})" >&2
        return 1
    }
    printf '%s\n' "$hub"
}

latest_antigravity() {
    local hub
    hub="$(latest_antigravity_hub)" || return
    printf '%s\n' "${hub%-*}"
}

latest_claude_desktop() {
    local version
    version="$(
        curl --retry 3 --retry-delay 2 --retry-all-errors \
            --connect-timeout 30 --max-time 120 -fsSL \
            'https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-amd64/Packages' |
            awk '
                /^Package: claude-desktop$/ { selected = 1; next }
                /^Package: / { selected = 0 }
                selected && /^Version: / { print $2 }
            ' |
            sort -V |
            tail -1
    )"
    [[ -n "$version" ]] || die 'cannot determine latest Claude Desktop version'
    printf '%s\n' "$version"
}

latest_parsec() {
    local temp_dir version
    temp_dir="$(mktemp -d)"
    curl --retry 3 --retry-delay 2 --retry-all-errors \
        --connect-timeout 30 --max-time 300 -fsSL \
        -o "${temp_dir}/parsec.deb" \
        'https://builds.parsec.app/package/parsec-linux.deb'
    (
        cd "$temp_dir"
        ar x parsec.deb
        tar -xOf control.tar.* ./control
    ) >"${temp_dir}/control"
    version="$(awk '$1 == "Version:" {print $2; exit}' "${temp_dir}/control")"
    [[ -n "$version" ]] || die 'cannot determine latest Parsec version'
    printf '%s\n' "$version"
    find "$temp_dir" -mindepth 1 -delete
    rmdir "$temp_dir"
}

latest_tailscale() {
    local effective version
    effective="$(
        curl --retry 3 --retry-delay 2 --retry-all-errors \
            --connect-timeout 30 --max-time 120 -fsSLI -o /dev/null \
            -w '%{url_effective}' \
            'https://pkgs.tailscale.com/stable/tailscale_latest_amd64.tgz'
    )"
    version="$(sed -n 's/.*tailscale_\([0-9][0-9.]*\)_amd64\.tgz.*/\1/p' <<<"$effective")"
    [[ -n "$version" ]] || die 'cannot determine latest Tailscale version'
    printf '%s\n' "$version"
}

latest_yandex_music() {
    local version
    # resources/app-update.yml in the packaged app points electron-builder's
    # own updater at this feed; same generic-provider latest-*.yml format
    # used by electron-builder generic providers, just not on GitHub here.
    version="$(
        curl --retry 3 --retry-delay 2 --retry-all-errors \
            --connect-timeout 30 --max-time 120 -fsSL \
            'https://desktop.app.music.yandex.net/stable/latest-linux.yml' |
            awk -F': ' '$1 == "version" { print $2; exit }'
    )"
    [[ -n "$version" ]] || die 'cannot determine latest Yandex Music version'
    printf '%s\n' "$version"
}

latest_chatgpt() (
    local deb arch version amd64_version=''
    deb="$(mktemp)" || return
    trap 'rm -f -- "$deb"' EXIT
    for arch in amd64 arm64; do
        # control.tar.xz precedes the large data member in both upstream DEBs.
        curl --retry 3 --retry-delay 2 --retry-all-errors --retry-max-time 60 \
            --connect-timeout 30 --max-time 60 -fsSL \
            --range 0-2097151 --max-filesize 2097152 -o "$deb" \
            "${chatgpt_deb_base_url}/chatgpt_${arch}.deb" || return
        version="$(
            ar p "$deb" control.tar.xz | tar -xJOf - ./control |
                awk -v arch="$arch" '
                    /^Architecture:/ { if (NF != 2) exit 1; architecture = $2; architectures++ }
                    /^Version:/ { if (NF != 2) exit 1; version = $2; versions++ }
                    END {
                        if (architectures != 1 || architecture != arch || versions != 1) exit 1
                        print version
                    }'
        )" || die "cannot verify ChatGPT version and architecture for ${arch}"
        if [[ "$arch" == amd64 ]]; then
            amd64_version="$version"
        elif [[ "$version" != "$amd64_version" ]]; then
            die "ChatGPT versions differ: amd64=${amd64_version}, arm64=${version}"
        fi
    done
    printf '%s\n' "$amd64_version"
)

upstream_source_published() {
    local url="$1"
    local status
    status="$(
        curl --retry 3 --retry-delay 2 --retry-all-errors \
            --connect-timeout 30 --max-time 120 -sSIL -o /dev/null -w '%{http_code}' "$url"
    )" || return 2
    case "$status" in
    2[0-9][0-9]) return 0 ;;
    404 | 410) return 1 ;;
    *) echo "package_updates: source probe returned HTTP ${status} for ${url}" >&2; return 2 ;;
    esac
}

latest_telegram() {
    local version probe_status=0
    # Follow the official release asset used by the recipe. The separate
    # td.telegram.org mirror can lag behind an already published GitHub release.
    version="$(github_latest_release telegramdesktop/tdesktop)" || return
    upstream_source_published \
        "https://github.com/telegramdesktop/tdesktop/releases/download/v${version}/td-setup-linux-x64-${version}.tar.xz" || probe_status=$?
    case "$probe_status" in
    0) printf '%s\n' "$version" ;;
    1)
        echo "package_updates: telegram ${version} is tagged upstream but its official Linux release asset is not published yet" >&2
        current_version telegram
        ;;
    *) return "$probe_status" ;;
    esac
}

latest_openbot() {
    local page=1 releases release_count versions
    local repository='nightly-labs/openbot'
    local -a candidates=()

    while :; do
        releases="$(github_json "https://api.github.com/repos/${repository}/releases?per_page=100&page=${page}")" || return
        release_count="$(jq -er 'if type == "array" then length else error("invalid release response") end' <<<"$releases")" || return
        versions="$(jq -r '
            .[]
            | select(.draft == false and .prerelease == false)
            | select(.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))
            | (.tag_name | ltrimstr("v")) as $version
            | .assets as $assets
            | select(all("x86_64", "arm64"; . as $arch |
                any($assets[];
                    .name == "OpenBot-\($version)-\($arch).AppImage" and .state == "uploaded" and .size > 0)))
            | $version
        ' <<<"$releases")" || return
        [[ -z "$versions" ]] || candidates+=("$versions")
        [[ "$release_count" -eq 100 ]] || break
        page=$((page + 1))
    done

    if [[ "${#candidates[@]}" -eq 0 ]]; then
        echo "package_updates: no stable OpenBot release with both Linux AppImages in ${repository}" >&2
        return 1
    fi
    printf '%s\n' "${candidates[@]}" | sort -V | tail -1
}

latest_version() {
    case "$1" in
    anidesk) latest_anidesk ;;
    antigravity) latest_antigravity ;;
    balena-etcher) github_latest_release balena-io/etcher ;;
    chatgpt) latest_chatgpt ;;
    claude) latest_claude_desktop ;;
    gnome-software-plugin-stplr) "${repo_root}/$1/.stapler/update-run" --latest ;;
    happ) github_latest_release Happ-proxy/happ-desktop ;;
    netbird) github_latest_release netbirdio/netbird ;;
    openbot) latest_openbot ;;
    opencode) github_latest_release anomalyco/opencode ;;
    parsec) latest_parsec ;;
    pineconemc) github_latest_release ElyPrismLauncher/Launcher ;;
    tailscale) latest_tailscale ;;
    telegram) latest_telegram ;;
    yandex-music) latest_yandex_music ;;
    *) die "unknown package: $1" ;;
    esac
}

check_package() {
    local package="$1"
    local current latest
    require_package "$package"
    current="$(current_version "$package")" || return
    latest="$(latest_version "$package")" || return
    printf '%s %s\n' "$current" "$latest"
}

check_all() {
    local package current latest status versions drift_status
    local unavailable=0
    local updates=0
    printf '%-24s %-24s %-24s %s\n' PACKAGE CURRENT LATEST STATUS
    for package in "${PACKAGES[@]}"; do
        if ! versions="$(check_package "$package")"; then
            printf '%-24s %-24s %-24s %s\n' "$package" unknown unknown unavailable
            [[ -z "${PACKAGE_UPDATE_FAILURES_FILE:-}" ]] ||
                printf '%s\n' "$package" >>"$PACKAGE_UPDATE_FAILURES_FILE"
            unavailable=1
            continue
        fi
        read -r current latest <<<"$versions"
        status=current
        if version_is_newer "$latest" "$current"; then
            status=update
            updates=1
        elif [[ "$current" == "$latest" ]] &&
            is_mutable_source_package "$package"; then
            if source_fingerprint_drifted "$package"; then
                status=checksum-drift
                updates=1
            else
                drift_status=$?
                if [[ "$drift_status" -gt 1 ]]; then
                    status=unavailable
                    unavailable=1
                    [[ -z "${PACKAGE_UPDATE_FAILURES_FILE:-}" ]] ||
                        printf '%s\n' "$package" >>"$PACKAGE_UPDATE_FAILURES_FILE"
                elif [[ -n "${PACKAGE_UPDATE_CURRENT_FILE:-}" ]]; then
                    printf '%s\n' "$package" >>"$PACKAGE_UPDATE_CURRENT_FILE"
                fi
            fi
        else
            [[ "$current" == "$latest" ]] || status=ahead
            if [[ -n "${PACKAGE_UPDATE_CURRENT_FILE:-}" ]]; then
                printf '%s\n' "$package" >>"$PACKAGE_UPDATE_CURRENT_FILE"
            fi
        fi
        printf '%-24s %-24s %-24s %s\n' "$package" "$current" "$latest" "$status"
    done
    [[ "$unavailable" -eq 0 ]] || return 1
    [[ "$updates" -eq 0 ]] || return 10
}

outdated_packages() {
    local package current latest versions drift_status needs_update
    local fingerprints_before fingerprints_after fingerprints_json
    for package in "${PACKAGES[@]}"; do
        fingerprints_json='{}'
        if is_mutable_source_package "$package"; then
            if ! fingerprints_before="$(source_fingerprints_json "$package")"; then
                echo "package_updates: source fingerprint failed for ${package}" >&2
                [[ -z "${PACKAGE_UPDATE_FAILURES_FILE:-}" ]] ||
                    printf '%s\n' "$package" >>"$PACKAGE_UPDATE_FAILURES_FILE"
                continue
            fi
        fi
        if ! versions="$(check_package "$package")"; then
            echo "package_updates: version detection failed for ${package}" >&2
            [[ -z "${PACKAGE_UPDATE_FAILURES_FILE:-}" ]] ||
                printf '%s\n' "$package" >>"$PACKAGE_UPDATE_FAILURES_FILE"
            continue
        fi
        if is_mutable_source_package "$package"; then
            if ! fingerprints_after="$(source_fingerprints_json "$package")"; then
                echo "package_updates: source fingerprint failed for ${package}" >&2
                [[ -z "${PACKAGE_UPDATE_FAILURES_FILE:-}" ]] ||
                    printf '%s\n' "$package" >>"$PACKAGE_UPDATE_FAILURES_FILE"
                continue
            fi
            if [[ "$fingerprints_before" != "$fingerprints_after" ]]; then
                echo "package_updates: mutable source changed during detection for ${package}" >&2
                [[ -z "${PACKAGE_UPDATE_FAILURES_FILE:-}" ]] ||
                    printf '%s\n' "$package" >>"$PACKAGE_UPDATE_FAILURES_FILE"
                continue
            fi
            fingerprints_json="$fingerprints_after"
        fi
        read -r current latest <<<"$versions"
        needs_update=0
        if version_is_newer "$latest" "$current"; then
            needs_update=1
        elif [[ "$current" == "$latest" ]] &&
            is_mutable_source_package "$package"; then
            if fingerprints_match_recipe "$package" "$fingerprints_json"; then
                :
            else
                drift_status=$?
                if [[ "$drift_status" -gt 1 ]]; then
                    echo "package_updates: source fingerprint failed for ${package}" >&2
                    [[ -z "${PACKAGE_UPDATE_FAILURES_FILE:-}" ]] ||
                        printf '%s\n' "$package" >>"$PACKAGE_UPDATE_FAILURES_FILE"
                    continue
                fi
                needs_update=1
            fi
        fi
        if [[ "$needs_update" -eq 1 ]]; then
            printf '%s\n' "$package"
            if [[ -n "${PACKAGE_UPDATE_PLAN_FILE:-}" ]]; then
                printf '%s\t%s\t%s\t%s\n' \
                    "$package" "$current" "$latest" "$fingerprints_json" \
                    >>"$PACKAGE_UPDATE_PLAN_FILE"
            fi
        elif [[ -n "${PACKAGE_UPDATE_CURRENT_FILE:-}" ]]; then
            printf '%s\n' "$package" >>"$PACKAGE_UPDATE_CURRENT_FILE"
        fi
    done
}

if [[ "${PACKAGE_UPDATES_LIB_ONLY:-0}" != 1 ]]; then
    case "${1:-}" in
    check)
        [[ "$#" -eq 2 ]] || die 'usage: package_updates.sh check <package>'
        check_package "$2"
        ;;
    check-all)
        [[ "$#" -eq 1 ]] || die 'usage: package_updates.sh check-all'
        check_all
        ;;
    outdated)
        [[ "$#" -eq 1 ]] || die 'usage: package_updates.sh outdated'
        outdated_packages
        ;;
    fingerprints)
        [[ "$#" -eq 2 ]] || die 'usage: package_updates.sh fingerprints <package>'
        is_mutable_source_package "$2" ||
            die "package has no mutable source fingerprint: $2"
        source_fingerprints "$2"
        ;;
    antigravity-hub)
        [[ "$#" -le 2 ]] || die 'usage: package_updates.sh antigravity-hub [version]'
        latest_antigravity_hub "${2:-}"
        ;;
    *)
        die 'usage: package_updates.sh {check <package>|check-all|outdated|fingerprints <package>|antigravity-hub [version]}'
        ;;
    esac
fi
