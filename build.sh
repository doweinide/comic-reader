#!/bin/bash

set -euo pipefail

# ==============================
# Flutter 多平台构建脚本
# 用法：
# ./build.sh android
# ./build.sh macos
# ./build.sh macos --local（本机 ad-hoc 签名）
# ./build.sh ios
# ./build.sh ios --no-codesign（仅编译，不能直接安装）
# ./build.sh all
# ./build.sh all --no-codesign（仅 iOS 不签名）
# ./build.sh video [--refresh]（macOS，按需刷新截图）
# ==============================

PLATFORM=${1:-}
IOS_CODESIGN=true
MACOS_LOCAL=false
ANDROID_LOCAL=false
IOS_IPA=false
REFRESH_SCREENSHOTS=false

usage() {
    echo "使用方法："
    echo "  bash build.sh android [--local]"
    echo "  bash build.sh macos [--local]"
    echo "  bash build.sh ios [--no-codesign|--ipa]"
    echo "  bash build.sh all [--no-codesign]（仅 Android/macOS/iOS）"
    echo "  bash build.sh windows（Windows 主机）"
    echo "  bash build.sh video [--refresh]（macOS，默认导出中英日三版，--refresh 先更新截图）"
    echo "iOS 默认签名；--no-codesign 只生成未签名 .app，不能直接安装或发布。"
    echo "macOS --local 使用本机 ad-hoc 签名，供本机测试。"
}

case "$PLATFORM" in
    android|macos|ios|windows|all|video) ;;
    *) usage; exit 1 ;;
esac

if [[ $# -gt 2 ]]; then
    usage
    exit 1
fi
case "$PLATFORM:${2-}" in
    *:) [[ $# -eq 1 ]] || { usage; exit 1; } ;;
    ios:--no-codesign|all:--no-codesign) IOS_CODESIGN=false ;;
    macos:--local) MACOS_LOCAL=true ;;
    android:--local) ANDROID_LOCAL=true ;;
    ios:--ipa) IOS_IPA=true ;;
    video:--refresh) REFRESH_SCREENSHOTS=true ;;
    *) usage; exit 1 ;;
esac

# 进入脚本所在目录，避免从其他目录执行时出问题
cd -P -- "$(dirname "$0")"

artifacts=()

record_artifact() {
    local label=$1 path="$PWD/$2"
    if [[ ! -e "$path" ]]; then
        printf '❌ 找不到 %s 构建产物：%s\n' "$label" "$path" >&2
        return 1
    fi
    artifacts+=("$label  $path")
}

print_artifacts() {
    printf '\n📦 本次构建产物（绝对路径）\n'
    if (( ${#artifacts[@]} )); then
        printf '  %s\n' "${artifacts[@]}"
    else
        printf '  本次没有可列出的构建产物。\n'
    fi
}

trap print_artifacts EXIT

build_android() {
    echo ""
    echo "========================================"
    echo "📦 开始构建 Android"
    echo "========================================"

    if [[ "$ANDROID_LOCAL" == false ]]; then
        export ORG_GRADLE_PROJECT_comicReaderRequireReleaseSigning=true
    else
        echo "本机测试构建：没有发布密钥时使用 debug 签名。"
    fi
    flutter build apk --release
    record_artifact "Android APK" "build/app/outputs/flutter-apk/app-release.apk"
    flutter build appbundle --release
    record_artifact "Android AAB" "build/app/outputs/bundle/release/app-release.aab"

    echo ""
    echo "✅ Android 构建完成"
}

build_macos() {
    echo ""
    echo "========================================"
    echo "🖥️ 开始构建 macOS"
    echo "========================================"

    local build_status=0
    if [[ "$MACOS_LOCAL" == true ]]; then
        echo "使用本机 ad-hoc 签名构建 macOS Release。"
        # Flutter 将这些环境变量传给本次 xcodebuild，Release 权限沿用工程配置。
        FLUTTER_XCODE_CODE_SIGN_IDENTITY=- \
        FLUTTER_XCODE_CODE_SIGN_STYLE=Manual \
        FLUTTER_XCODE_DEVELOPMENT_TEAM= \
        FLUTTER_XCODE_PROVISIONING_PROFILE= \
        FLUTTER_XCODE_PROVISIONING_PROFILE_SPECIFIER= \
            flutter build macos --release || build_status=$?
    else
        flutter build macos --release || build_status=$?
    fi
    if [[ "$build_status" -ne 0 ]]; then
        echo "❌ macOS 构建失败（退出码 ${build_status}），未完成本次构建。" >&2
        if [[ "$MACOS_LOCAL" == false ]]; then
            echo "若日志出现 No profiles，本机测试可运行 bash build.sh macos --local。" >&2
            echo "需要团队签名时，在 Xcode 打开 macos/Runner.xcworkspace，配置 Runner 的 Release 团队、证书和描述文件。" >&2
        fi
        return "$build_status"
    fi

    local app_name
    app_name=$(<macos/Flutter/ephemeral/.app_filename)
    if [[ "$app_name" != *.app ]]; then
        echo "❌ 无法读取 macOS 构建产物的应用包名。" >&2
        return 1
    fi
    record_artifact "macOS APP" "build/macos/Build/Products/Release/$app_name"

    echo ""
    if [[ "$MACOS_LOCAL" == true ]]; then
        echo "✅ macOS 本机测试构建完成（ad-hoc 签名）"
    else
        echo "✅ macOS 构建完成"
    fi
}

build_ios() {
    echo ""
    echo "========================================"
    echo "📱 开始构建 iOS"
    echo "========================================"

    local build_status=0
    if [[ "$IOS_IPA" == true ]]; then
        local export_args=()
        if [[ -n "${IOS_EXPORT_OPTIONS_PLIST:-}" ]]; then
            [[ -f "$IOS_EXPORT_OPTIONS_PLIST" ]] || { echo "IPA 导出配置不存在" >&2; return 1; }
            export_args=(--export-options-plist="$IOS_EXPORT_OPTIONS_PLIST")
        fi
        flutter build ipa --release "${export_args[@]}"
        local ipa
        for ipa in build/ios/ipa/*.ipa; do
            record_artifact "iOS IPA" "$ipa"
        done
        return
    fi
    if [[ "$IOS_CODESIGN" == false ]]; then
        echo "仅编译 iOS 未签名 .app；安装到真机前必须另行签名。"
        flutter build ios --release --no-codesign || build_status=$?
    else
        flutter build ios --release || build_status=$?
    fi
    if [[ "$build_status" -ne 0 ]]; then
        echo "❌ iOS 构建失败（退出码 ${build_status}），未完成本次构建。" >&2
        if [[ "$IOS_CODESIGN" == true ]]; then
            echo "若日志出现 No Account for Team / No profiles：" >&2
            echo "  1. 在 Xcode > Settings > Accounts 登录有权使用目标团队的 Apple 账号。" >&2
            echo "  2. 打开 ios/Runner.xcworkspace，在 Runner > Signing & Capabilities 选择有效 Team，启用自动签名并确认描述文件。" >&2
            echo "  3. 保留现有 Bundle Identifier；配置完成后重新运行本命令。" >&2
            echo "仅需编译检查时：bash build.sh ios --no-codesign（产物不能直接安装或发布）。" >&2
        fi
        return "$build_status"
    fi

    echo ""
    if [[ "$IOS_CODESIGN" == false ]]; then
        record_artifact "iOS APP（未签名）" "build/ios/iphoneos/Runner.app"
        echo "✅ iOS 未签名编译完成（不能直接安装或发布）"
    else
        record_artifact "iOS APP" "build/ios/iphoneos/Runner.app"
        echo "✅ iOS 签名构建完成（.app；未导出 IPA）"
    fi
}

build_windows() {
    case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*) ;;
        *) echo "Windows Release 必须在配置 Flutter 与 Visual Studio 的 Windows 主机构建。" >&2; return 1 ;;
    esac
    flutter build windows --release
    local release_path="build/windows/x64/runner/Release"
    record_artifact "Windows Release 目录（未自动签名）" "$release_path"
}

prepare() {
    echo ""
    echo "========================================"
    echo "🚀 准备 Flutter 项目"
    echo "========================================"

    flutter pub get
}

if [[ "$PLATFORM" == video ]]; then
    if [[ "$(uname -s)" != Darwin ]]; then
        echo "宣传片需要在安装了 Xcode 命令行工具和 FFmpeg 的 macOS 主机生成。" >&2
        exit 1
    fi
    if [[ "$REFRESH_SCREENSHOTS" == true ]]; then
        prepare
        bash tool/showcase/build.sh
    else
        bash tool/showcase/build.sh --video-only
    fi
    record_artifact "中文宣传片 MP4" "docs/media/comic-reader.mp4"
    record_artifact "英文宣传片 MP4" "docs/media/comic-reader-en.mp4"
    record_artifact "日文宣传片 MP4" "docs/media/comic-reader-ja.mp4"
    exit 0
fi

if [[ "$PLATFORM" == android || "$PLATFORM" == all ]] && [[ "$ANDROID_LOCAL" == false ]] && [[ ! -f android/key.properties ]]; then
    echo "正式 Android 构建缺少 android/key.properties；本机测试使用 bash build.sh android --local。" >&2
    exit 1
fi
if [[ "$PLATFORM" == windows ]]; then
    case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*) ;;
        *) echo "Windows Release 必须在 Windows 主机构建。" >&2; exit 1 ;;
    esac
fi
prepare
case "$PLATFORM" in
    android) build_android ;;
    macos) build_macos ;;
    ios) build_ios ;;
    windows) build_windows ;;
    all)
        build_android
        build_macos
        build_ios

        echo ""
        echo "========================================"
        if [[ "$IOS_CODESIGN" == false ]]; then
            echo "🎉 各平台编译完成；iOS 产物未签名，不能直接安装或发布。"
        else
            echo "🎉 本次 Android/macOS/iOS 构建完成（Windows 需在对应主机构建）。"
        fi
        echo "========================================"
        ;;

esac
